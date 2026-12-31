resource "aws_instance" "main" {
  instance_type          = var.instance_type
  ami                    = local.ami_id
  subnet_id              = local.private_subnet_id
  vpc_security_group_ids = [local.sg_id]


  tags = merge(var.component_tags,
    local.common_tags, {
      Name = "${var.project_name}-${var.environment}-${var.component}"
  })

}


resource "terraform_data" "main" {
  # Re-triggers whenever the script file changes
 triggers_replace = [
  aws_instance.main.id,
  filemd5("${path.module}/bootstrap.sh")
]

connection {
    type        = "ssh"
    user        = "ec2-user"
    password = "DevOps321"
    host        = aws_instance.main.private_ip
  }

  # 2. Copy the local file to /tmp on the remote machine
  provisioner "file" {
    source      = "${path.module}/bootstrap.sh"
    destination = "/tmp/bootstrap.sh"
  }

  # 3. Move the file to a restricted directory and set permissions
  provisioner "remote-exec" {
    inline = [
      "chmod +x /tmp/bootstrap.sh",
      "sudo sh /tmp/bootstrap.sh ${var.component} ${var.environment}"
    ]
  }

} 


resource "aws_ec2_instance_state" "stop_server" {
  instance_id = aws_instance.main.id
  state       = "stopped"
  
  # Optional: Set to true if the instance hangs during a normal shutdown
  force       = false 
  depends_on = [ terraform_data.main ]
}



resource "aws_ami_from_instance" "custom_ami" {
  name               = "${var.project_name}-${var.environment}-${var.component}"
  source_instance_id = aws_instance.main.id

  # Ensures the instance is fully stopped before taking the snapshot
  depends_on = [aws_ec2_instance_state.stop_server]

  tags = {
    Name = "${var.project_name}-${var.environment}-${var.component}"
  }
}


resource "aws_launch_template" "main" {
  name = "${local.common_name}-${var.component}"

  image_id = aws_ami_from_instance.custom_ami.id
  instance_initiated_shutdown_behavior = "terminate"

  instance_type = "t3.micro"
  vpc_security_group_ids = [local.sg_id]
  update_default_version = true
  tag_specifications {
    resource_type = "instance"

    tags = merge(
        local.common_tags,
        {
            Name = "${local.common_name}-${var.component}"
        }
    )
  }

  tag_specifications {
    resource_type = "volume"

    tags = merge(
        local.common_tags,
        {
            Name = "${local.common_name}-${var.component}"
        }
    )
  }
}


resource "aws_lb_target_group" "main" {
  name     = "${local.common_name}-${var.component}"
  port     = var.component == "frontend" ? 80 : 8080
  protocol = "HTTP"
  vpc_id   = local.vpc_id

  deregistration_delay = 10

  health_check {
    healthy_threshold = 2
    interval = 10
    matcher = "200-299"
    path = var.component == "frontend" ? "/" : "/health"
    port = var.component == "frontend" ? 80 : 8080
    protocol = "HTTP"
    timeout = 5
    unhealthy_threshold = 2
  }
}



resource "aws_autoscaling_group" "main" {
  name                      = "${local.common_name}-${var.component}"
  max_size                  = 3 # Autosccaling can create max upto 5 instances
  min_size                  = 1 # All the time, it should maintain atleast 1
  health_check_grace_period = 120 # 120sec, autoscaling will not do the health checks
  health_check_type         = "ELB"
  desired_capacity          = 2 # Start with 2 instances
  force_delete              = true
  
  launch_template {
    id      = aws_launch_template.main.id
    version = "$Latest"
  }

  vpc_zone_identifier       = local.private_subnet_ids
  target_group_arns = [aws_lb_target_group.main.arn]

  instance_refresh{
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
    triggers = ["launch_template"]
  }

  dynamic "tag" {
    for_each = merge(
      local.common_tags,
      {
        Name = "${local.common_name}-${var.component}"
      }
    )
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    } 
  }

  timeouts {
    delete = "15m"
  }
}



resource "aws_autoscaling_policy" "main" {
  name                   = "${local.common_name}-${var.component}"
  autoscaling_group_name = aws_autoscaling_group.main.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value = 75.0
  }
}

resource "aws_lb_listener_rule" "main" {
  listener_arn = local.alb_listner_arn
  priority     = var.rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.main.arn
  }

  condition {
    host_header {
      values = ["local.host_header"]
    }
  }
}

resource "terraform_data" "delete" {
  triggers_replace = [
    aws_instance.main.id
  ]
  depends_on = [aws_autoscaling_policy.main]

  provisioner "local-exec" {
    command = "aws ec2 terminate-instances --instance-ids ${aws_instance.main.id}"
  }
}

