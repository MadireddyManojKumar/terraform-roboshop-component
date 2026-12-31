locals {
  ami_id            = data.aws_ami.main.id
  sg_id     = data.aws_ssm_parameter.sec_grp_id.value
  
  private_subnet_id = split(",", data.aws_ssm_parameter.private_subnet_ids.value)[0]
  private_subnet_ids = split(",", data.aws_ssm_parameter.private_subnet_ids.value)
  common_name = "${var.project_name}-${var.environment}"
  vpc_id= data.aws_ssm_parameter.vpc_id.value
   backend_alb_listener_arn = data.aws_ssm_parameter.backend_alb_listener_arn.value
   frontedn_alb_listener_arn = data.aws_ssm_parameter.frontend_alb_listener_arn.value
   alb_listner_arn = var.component == "frontend" ? local.frontedn_alb_listener_arn : local.backend_alb_listener_arn
   
   host_header = var.component == "frontend" ? "${var.project_name}-${var.environment}.${var.domain_name}" :   "${var.component}.backend-alb-${var.environment}.${var.domain_name}"
  
 
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    terraform   = "true"
  }
}