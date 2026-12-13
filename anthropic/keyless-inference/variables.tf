variable "anthropic_organization_id" {
  description = "Your Anthropic organization's ID, a UUID: `ant auth status` shows it."
  type        = string
}

variable "anthropic_profile" {
  description = "The `ant` profile with the org:admin scope."
  type        = string
  default     = "admin"
}

variable "warden_address" {
  description = "Warden's address, the one you ran `warden login` for."
  type        = string
  default     = "http://127.0.0.1:8400"
}
