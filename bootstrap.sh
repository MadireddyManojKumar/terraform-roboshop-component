#!/bin/bash

component=$1
environment=$2
dnf install ansible python3-pip -y

# needed by the amazon.aws.ssm_parameter lookup, must be ready before the playbook starts
pip3 install boto3 botocore


cd /home/ec2-user
git clone https://github.com/MadireddyManojKumar/roboshop_ansible_v3.git
cd roboshop_ansible_v3
git pull
#ansible-playbook -i inventory.ini -c local -e component=mongodb main.yaml
ansible-playbook  -i inventory.ini -e component=$component -e env=$environment main.yaml