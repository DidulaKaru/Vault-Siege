variable "resource_group_name" {
  type = string
}

variable "dns_label" {
  type = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,61}[a-z0-9]$", var.dns_label))
    error_message = "Use a 3–63 character Azure DNS label beginning with a lowercase letter."
  }
}

variable "jenkins_ssh_cidr" {
  type = string

  validation {
    condition     = can(cidrnetmask(var.jenkins_ssh_cidr)) && !endswith(var.jenkins_ssh_cidr, "/0")
    error_message = "Use a restricted IPv4 CIDR for the Jenkins agent, such as its egress IP with /32."
  }
}

variable "ssh_public_key" {
  type = string
}
