output "state_machine_name" {
  description = "Name of the attendance ETL orchestration state machine."
  value       = aws_sfn_state_machine.etl_orchestration.name
}

output "state_machine_arn" {
  description = "ARN of the orchestration state machine; the schedule targets this."
  value       = aws_sfn_state_machine.etl_orchestration.arn
}
