resource "aws_instance" "catalogue" {
  instance_type          = var.instance_type
  ami                    = local.ami_id
  subnet_id              = local.private_subnet_id
  vpc_security_group_ids = [local.catalogue_sg_id]


  tags = merge(var.catalogue_tags,
    local.common_tags, {
      Name = "${var.project_name}-${var.environment}-catalogue"
  })

}


resource "terraform_data" "catalogue" {
  # Re-triggers whenever the script file changes
 triggers_replace = [
  aws_instance.catalogue.id,
  filemd5("${path.module}/bootstrap.sh")
]

connection {
    type        = "ssh"
    user        = "ec2-user"
    password = "DevOps321"
    host        = aws_instance.catalogue.private_ip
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
      "sudo sh /tmp/bootstrap.sh catalogue ${var.environment}"
    ]
  }

} 


resource "aws_ec2_instance_state" "catalogue_stop_server" {
  instance_id = aws_instance.catalogue.id
  state       = "stopped"
  
  # Optional: Set to true if the instance hangs during a normal shutdown
  force       = false 
  depends_on = [ terraform_data.catalogue ]
}



resource "aws_ami_from_instance" "catalogue_custom_ami" {
  name               = "${var.project_name}-${var.environment}-catalogue"
  source_instance_id = aws_instance.catalogue.id

  # Ensures the instance is fully stopped before taking the snapshot
  depends_on = [aws_ec2_instance_state.catalogue_stop_server]

  tags = {
    Name = "${var.project_name}-${var.environment}-catalogue"
  }
}


resource "aws_launch_template" "catalogue" {
  name = "${local.common_name}-catalogue"

  image_id = aws_ami_from_instance.catalogue_custom_ami.id
  instance_initiated_shutdown_behavior = "terminate"

  instance_type = "t3.micro"
  vpc_security_group_ids = [local.catalogue_sg_id]
  update_default_version = true
  tag_specifications {
    resource_type = "instance"

    tags = merge(
        local.common_tags,
        {
            Name = "${local.common_name}-catalogue"
        }
    )
  }

  tag_specifications {
    resource_type = "volume"

    tags = merge(
        local.common_tags,
        {
            Name = "${local.common_name}-catalogue"
        }
    )
  }
}


resource "aws_lb_target_group" "catalogue" {
  name     = "${local.common_name}-catalogue"
  port     = 8080
  protocol = "HTTP"
  vpc_id   = local.vpc_id

  deregistration_delay = 10

  health_check {
    healthy_threshold = 2
    interval = 10
    matcher = "200-299"
    path = "/health"
    port = 8080
    protocol = "HTTP"
    timeout = 5
    unhealthy_threshold = 2
  }
}



resource "aws_autoscaling_group" "catalogue" {
  name                      = "${local.common_name}-catalogue"
  max_size                  = 3 # Autosccaling can create max upto 5 instances
  min_size                  = 1 # All the time, it should maintain atleast 1
  health_check_grace_period = 120 # 120sec, autoscaling will not do the health checks
  health_check_type         = "ELB"
  desired_capacity          = 2 # Start with 2 instances
  force_delete              = true
  
  launch_template {
    id      = aws_launch_template.catalogue.id
    version = "$Latest"
  }

  vpc_zone_identifier       = local.private_subnet_ids
  target_group_arns = [aws_lb_target_group.catalogue.arn]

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
        Name = "${local.common_name}-catalogue"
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



resource "aws_autoscaling_policy" "catalogue" {
  name                   = "${local.common_name}-catalogue"
  autoscaling_group_name = aws_autoscaling_group.catalogue.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value = 75.0
  }
}

resource "aws_lb_listener_rule" "catalogue" {
  listener_arn = local.backend_alb_listener_arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.catalogue.arn
  }

  condition {
    host_header {
      values = ["catalogue.backend-alb-${var.environment}.${var.domain_name}"]
    }
  }
}

resource "terraform_data" "catalogue_delete" {
  triggers_replace = [
    aws_instance.catalogue.id
  ]
  depends_on = [aws_autoscaling_policy.catalogue]

  provisioner "local-exec" {
    command = "aws ec2 terminate-instances --instance-ids ${aws_instance.catalogue.id}"
  }
}

