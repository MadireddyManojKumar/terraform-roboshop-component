variable "instance_type" {
  default = "t3.micro"
}

variable "project_name" {
  default = "roboshop"
}

variable "environment" {
  default = "dev"
}

variable "component" {
 type = string
}



variable "component_tags" {
  default = {
    description = "tags for roboshop component"
  }
}


variable "domain_name" {
  default = "manojkumar.blog"
}

variable "rule_priority" {
  type= string
}
