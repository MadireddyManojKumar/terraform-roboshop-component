variable "instance_type" {
  default = "t3.micro"
}

variable "project_name" {
  default = "roboshop"
}

variable "environment" {
  default = "dev"
}


variable "catalogue_tags" {
  default = {
    description = "rabbitmq server launching from bastion server"
  }
}


variable "domain_name" {
  default = "manojkumar.blog"
}
