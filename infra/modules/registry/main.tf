# Private container registry for the app image.
# Tags are immutable (a tag = one git SHA forever) and every push is scanned.

variable "prefix" {
  type = string
}

resource "aws_ecr_repository" "app" {
  name                 = "${var.prefix}-campus-app"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true # lab teardown: delete even with images inside

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}

# Keep the last 15 images; older ones are deleted automatically (cost).
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "keep last 15 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 15
      }
      action = { type = "expire" }
    }]
  })
}

output "repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "registry" {
  description = "Registry host, e.g. 123456789012.dkr.ecr.us-east-1.amazonaws.com"
  value       = split("/", aws_ecr_repository.app.repository_url)[0]
}
