test containerize using : 
docker build -t agency-dashboard .
Run locally:
docker run -p 3000:3000 -e NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY=... -e CLERK_SECRET_KEY=... agency-dashboard



Prepare Terraform deployment: 
Install Terraform  +  AWS CLI ( configure AWS credentials)

than add you real real varibals in /terraform/terraform.tfvars 


eploy AWS infra


cd terraform
terraform init
terraform plan   
terraform apply  