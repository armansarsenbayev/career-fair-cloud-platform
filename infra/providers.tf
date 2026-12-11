provider "aws" {
  region = var.region

  # Every resource gets the Project tag with the variant prefix.
  default_tags {
    tags = {
      Project   = var.resource_prefix
      Owner     = replace(var.owner, "/[()]/", "") # SSM tags do not allow ( )
      Theme     = var.theme
      Course    = "CSS4005"
      ManagedBy = "terraform"
    }
  }
}
