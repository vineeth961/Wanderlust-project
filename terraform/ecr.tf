# Image registry. force_delete lets `terraform destroy` remove repositories that still hold images.
resource "aws_ecr_repository" "app" {
  for_each = toset(["wanderlust-backend-beta", "wanderlust-frontend-beta"])

  name                 = each.key
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}
