variable "warden_address" {
  description = "Warden's address, the one you ran `warden login` for."
  type        = string
  default     = "http://127.0.0.1:8400"
}

variable "openbao_address" {
  description = "OpenBao's address, as Terraform and Warden reach it."
  type        = string
  default     = "http://127.0.0.1:8200"
}

variable "openbao_token" {
  description = "The root token of the dev-mode OpenBao."
  type        = string
  sensitive   = true
  default     = "root"
}

# The aud of what Warden signs for OpenBao.
variable "openbao_audience" {
  type    = string
  default = "openbao"
}
