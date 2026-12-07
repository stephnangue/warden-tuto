variable "region" {
  description = "The AWS region of the buckets."
  type        = string
  default     = "eu-west-1"
}

variable "warden_address" {
  description = "Warden's address, the one you ran `warden login` for."
  type        = string
  default     = "http://127.0.0.1:8400"
}
