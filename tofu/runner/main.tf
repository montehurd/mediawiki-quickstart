terraform {
  required_version = ">= 1.5.0"
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "2.1.0"
    }
  }
}

# Lets the instance register itself with GitLab on first boot. Left empty, the
# runner is installed but not registered
variable "gitlab_runner_token" {
  type      = string
  default   = ""
  sensitive = true
  validation {
    condition     = can(regex("^(glrt-[A-Za-z0-9_.-]+)?$", var.gitlab_runner_token))
    error_message = "Expected a runner authentication token, which starts with \"glrt-\"."
  }
}

resource "openstack_compute_instance_v2" "quickstart_ci_runner" {
  name            = "ci-runner"
  image_name      = "debian-13.0-trixie"
  flavor_name     = "g4.cores2.ram4.disk20"
  security_groups = ["default"]
  network {
    name = "VLAN/legacy"
  }
  user_data = templatefile("${path.module}/cloudconfig.yml", {
    gitlab_runner_token = var.gitlab_runner_token
  })
  lifecycle {
    # Cloud VPS renames a base image once a newer build replaces it
    ignore_changes = [user_data, image_name]
  }
}

output "instance_ip" {
  value = openstack_compute_instance_v2.quickstart_ci_runner.access_ip_v4
}
