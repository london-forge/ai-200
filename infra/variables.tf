variable "project_name" {
  description = "Short project identifier used in resource naming."
  type        = string
  default     = "ai200"
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
  default     = "dev"
}

variable "location" {
  description = "Azure region for resources."
  type        = string
  default     = "westus2"
}

variable "openai_location" {
  description = "Azure region for OpenAI resources."
  type        = string
  default     = "eastus2"
}

variable "tags" {
  description = "Common tags applied to all resources."
  type        = map(string)
  default     = {}
}
