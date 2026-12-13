variable "region" {
  description = "The AWS region the agent calls Bedrock in. The models are reached through its US inference profiles."
  type        = string
  default     = "us-east-1"
}

variable "warden_address" {
  description = "Warden's address, the one you ran `warden login` for."
  type        = string
  default     = "http://127.0.0.1:8400"
}
