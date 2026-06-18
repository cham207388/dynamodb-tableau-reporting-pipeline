# DynamoDB -> Tableau reporting pipeline
# Run `make help` for available commands.

SHELL := /bin/bash
INFRA_DIR := infra
SEED_DIR := seed-data
VENV_DIR := $(SEED_DIR)/.venv
PYTHON := $(VENV_DIR)/bin/python
PIP := $(VENV_DIR)/bin/pip

DEMO_TFVARS := terraform.demo.tfvars
PROD_TFVARS := terraform.prod.tfvars

AWS_PROFILE ?=
AWS_REGION ?= us-east-1
DEMO_ENVIRONMENT ?= dev

# Optional: pass AWS profile/region to Terraform and AWS CLI.
ifdef AWS_PROFILE
export AWS_PROFILE
TF_VAR_aws_region := $(AWS_REGION)
export AWS_DEFAULT_REGION := $(AWS_REGION)
endif

ifndef AWS_PROFILE
export AWS_DEFAULT_REGION := $(AWS_REGION)
endif

TF := terraform -chdir=$(INFRA_DIR)
DEMO_VAR_FILE := -var-file=$(DEMO_TFVARS)
PROD_VAR_FILE := -var-file=$(PROD_TFVARS)

.PHONY: help
help: ## Show available commands
	@grep -E '^[a-zA-Z0-9_.-]+:.*##' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*## "}; {printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2}'

.PHONY: init
init: ## Initialize Terraform in infra/
	$(TF) init -upgrade

.PHONY: fmt
fmt: ## Format Terraform files
	$(TF) fmt -recursive

.PHONY: validate
validate: init ## Validate Terraform configuration
	$(TF) validate

.PHONY: plan-demo
plan-demo: init ## Plan demo stack (sample tables + seed workflow)
	$(TF) plan $(DEMO_VAR_FILE)

.PHONY: plan-prod
plan-prod: init ## Plan production stack
	$(TF) plan $(PROD_VAR_FILE)

.PHONY: apply-demo
apply-demo: init ## Apply demo stack
	$(TF) apply $(DEMO_VAR_FILE) --auto-approve

.PHONY: apply-prod
apply-prod: init ## Apply production stack
	$(TF) apply $(PROD_VAR_FILE) --auto-approve

.PHONY: prepare-destroy-demo
prepare-destroy-demo: init ## Apply force_destroy flags on S3 bucket and Athena workgroup before teardown
	$(TF) apply $(DEMO_VAR_FILE) -auto-approve \
		-target=aws_s3_bucket.analytics \
		-target=aws_athena_workgroup.reporting

.PHONY: empty-demo-bucket
empty-demo-bucket: ## Delete all objects from the demo analytics bucket (ignore if missing)
	@BUCKET=$$($(TF) output -raw analytics_bucket_name 2>/dev/null || \
	  grep -E '^\s*analytics_bucket_name\s*=' $(INFRA_DIR)/$(DEMO_TFVARS) | head -1 | sed -E 's/.*=\s*"([^"]+)".*/\1/'); \
	echo "Force-emptying s3://$$BUCKET ..."; \
	aws s3 rb "s3://$$BUCKET" --force --region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) 2>/dev/null || true

.PHONY: destroy-demo
destroy-demo: prepare-destroy-demo empty-demo-bucket ## Destroy demo stack
	$(TF) destroy $(DEMO_VAR_FILE) --auto-approve

.PHONY: destroy-prod
destroy-prod: init ## Destroy production stack
	$(TF) destroy $(PROD_VAR_FILE) --auto-approve

.PHONY: output-demo
output-demo: ## Show Terraform outputs for demo stack (reads from Terraform state)
	$(TF) output

.PHONY: output-prod
output-prod: ## Show Terraform outputs for production stack (reads from Terraform state)
	$(TF) output

.PHONY: seed-venv
seed-venv: ## Create Python virtualenv for seed-data
	python3 -m venv $(VENV_DIR)
	$(PIP) install --upgrade pip
	$(PIP) install -r $(SEED_DIR)/requirements.txt

.PHONY: seed-dry-run
seed-dry-run: seed-venv ## Generate sample data without writing to DynamoDB
	$(PYTHON) $(SEED_DIR)/seed_dynamodb_reporting_data.py \
		--environment $(DEMO_ENVIRONMENT) \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--dry-run

.PHONY: seed
seed: seed-venv ## Load sample e-commerce data into demo DynamoDB tables
	$(PYTHON) $(SEED_DIR)/seed_dynamodb_reporting_data.py \
		--environment $(DEMO_ENVIRONMENT) \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--customers-count 100 \
		--products-count 50 \
		--orders-count 500 \
		--inventory-events-per-product 5

.PHONY: seed-small
seed-small: seed-venv ## Load a smaller dataset for quick local testing
	$(PYTHON) $(SEED_DIR)/seed_dynamodb_reporting_data.py \
		--environment $(DEMO_ENVIRONMENT) \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--customers-count 25 \
		--products-count 20 \
		--orders-count 50 \
		--inventory-events-per-product 3

.PHONY: demo-setup
demo-setup: apply-demo seed ## Deploy demo infra and load seed data
	@echo "Demo setup complete. Run 'make run-pipeline-demo' to execute the pipeline once."

.PHONY: run-pipeline-demo
run-pipeline-demo: ## Manually start the Step Functions workflow (demo)
	@STATE_MACHINE_ARN=$$($(TF) output -raw step_function_arn); \
	SCHEDULE_NAME=$$($(TF) output -raw eventbridge_schedule_name); \
	if [ -z "$$STATE_MACHINE_ARN" ] || [ -z "$$SCHEDULE_NAME" ]; then \
		echo "Missing Terraform outputs. Run 'make apply-demo' in this workspace first." >&2; \
		exit 1; \
	fi; \
	SCHEDULE_INPUT=$$(aws scheduler get-schedule \
		--name "$$SCHEDULE_NAME" \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--query 'Target.Input' --output text); \
	echo "Starting Step Functions execution for $$STATE_MACHINE_ARN"; \
	aws stepfunctions start-execution \
		--state-machine-arn "$$STATE_MACHINE_ARN" \
		--input "$$SCHEDULE_INPUT" \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),)

.PHONY: run-pipeline-prod
run-pipeline-prod: ## Manually start the Step Functions workflow (prod)
	@STATE_MACHINE_ARN=$$($(TF) output -raw step_function_arn); \
	SCHEDULE_NAME=$$($(TF) output -raw eventbridge_schedule_name); \
	if [ -z "$$STATE_MACHINE_ARN" ] || [ -z "$$SCHEDULE_NAME" ]; then \
		echo "Missing Terraform outputs. Run 'make apply-prod' in this workspace first." >&2; \
		exit 1; \
	fi; \
	SCHEDULE_INPUT=$$(aws scheduler get-schedule \
		--name "$$SCHEDULE_NAME" \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--query 'Target.Input' --output text); \
	echo "Starting Step Functions execution for $$STATE_MACHINE_ARN"; \
	aws stepfunctions start-execution \
		--state-machine-arn "$$STATE_MACHINE_ARN" \
		--input "$$SCHEDULE_INPUT" \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),)

.PHONY: check-demo-tables
check-demo-tables: ## Verify demo DynamoDB tables exist
	@for table in customers products orders order-items payments inventory-events; do \
		echo "Checking $(DEMO_ENVIRONMENT)-reporting-$$table ..."; \
		aws dynamodb describe-table \
			--table-name "$(DEMO_ENVIRONMENT)-reporting-$$table" \
			--region $(AWS_REGION) \
			$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
			--query 'Table.TableStatus' --output text; \
	done

.PHONY: lambda-logs
lambda-logs: ## Tail check-export Lambda logs
	aws logs tail /aws/lambda/dynamodb-tableau-reporting-dev-check-export --since 30m \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),)

.PHONY: catalog-status
catalog-status: ## Verify Glue database, crawlers, and catalog tables
	@DB=$$($(TF) output -raw glue_database_name); \
	echo "Glue database: $$DB"; \
	echo ""; \
	echo "Database metadata:"; \
	aws glue get-database --name "$$DB" --region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--query 'Database.{Name:Name,Location:LocationUri}' --output table 2>&1 || echo "Database not found."; \
	echo ""; \
	echo "Catalog tables:"; \
	aws glue get-tables --database-name "$$DB" --region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--query 'TableList[*].{Name:Name,Location:StorageDescriptor.Location}' --output table; \
	echo ""; \
	echo "Crawler status:"; \
	for name in $$($(TF) output -json glue_crawler_names | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)))'); do \
		aws glue get-crawler --name "$$name" --region $(AWS_REGION) \
			$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
			--query 'Crawler.{Name:Name,State:State,LastCrawl:LastCrawl.Status,Error:LastCrawl.ErrorMessage}' \
			--output table; \
	done

.PHONY: run-crawlers
run-crawlers: ## Start all Glue crawlers to register curated Parquet in the catalog
	@for name in $$($(TF) output -json glue_crawler_names | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)))'); do \
		echo "Starting crawler $$name ..."; \
		aws glue start-crawler --name "$$name" --region $(AWS_REGION) \
			$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) || true; \
	done
	@echo "Crawlers started. Wait ~1-2 min, then run: make catalog-status"

.PHONY: pipeline-status
pipeline-status: ## Show recent Step Functions executions and latest run details
	@STATE_MACHINE_ARN=$$($(TF) output -raw step_function_arn); \
	echo "State machine: $$STATE_MACHINE_ARN"; \
	echo ""; \
	echo "Recent executions:"; \
	aws stepfunctions list-executions \
		--state-machine-arn "$$STATE_MACHINE_ARN" \
		--max-results 10 \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--query 'executions[*].{Execution:name,Status:status,Started:startDate,Stopped:stopDate}' \
		--output table; \
	echo ""; \
	EXEC_ARN=$$(aws stepfunctions list-executions \
		--state-machine-arn "$$STATE_MACHINE_ARN" \
		--max-results 1 \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--query 'executions[0].executionArn' --output text); \
	if [ "$$EXEC_ARN" = "None" ] || [ -z "$$EXEC_ARN" ]; then \
		echo "No executions found."; \
		exit 0; \
	fi; \
	echo "Latest execution details:"; \
	aws stepfunctions describe-execution \
		--execution-arn "$$EXEC_ARN" \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--query '{ExecutionArn:executionArn,Status:status,Started:startDate,Stopped:stopDate,Error:error,Cause:cause}' \
		--output json

.PHONY: glue-status
glue-status: ## Show latest Glue job runs and error messages
	@JOB_NAME=$$($(TF) output -raw glue_job_name); \
	echo "Glue job: $$JOB_NAME"; \
	aws glue get-job-runs \
		--job-name "$$JOB_NAME" \
		--max-results 5 \
		--region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) \
		--query 'JobRuns[*].{RunId:Id,State:JobRunState,Started:StartedOn,Error:ErrorMessage}' \
		--output json

.PHONY: glue-logs
glue-logs: glue-status ## Tail Glue logs (job log group + standard Glue groups)
	@JOB_NAME=$$($(TF) output -raw glue_job_name); \
	JOB_LOG_GROUP="/aws-glue/jobs/$$JOB_NAME"; \
	echo "Tailing $$JOB_LOG_GROUP ..."; \
	aws logs tail "$$JOB_LOG_GROUP" --since 2h --region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) 2>/dev/null || true; \
	echo "Tailing /aws-glue/jobs/error ..."; \
	aws logs tail /aws-glue/jobs/error --since 2h --region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) 2>/dev/null || true; \
	echo "Tailing /aws-glue/jobs/output ..."; \
	aws logs tail /aws-glue/jobs/output --since 2h --region $(AWS_REGION) \
		$(if $(AWS_PROFILE),--profile $(AWS_PROFILE),) 2>/dev/null || true

.PHONY: tableau-connect
tableau-connect: ## Print Tableau Athena connection settings and IAM access-key command
	@echo "Tableau Amazon Athena connection settings:"
	@$(TF) output -json tableau_connection | python3 -m json.tool
	@echo ""
	@echo "Create IAM access keys for Tableau (save the SecretAccessKey immediately):"
	@USER=$$($(TF) output -json tableau_connection | python3 -c 'import json,sys; print(json.load(sys.stdin).get("iam_user") or "")'); \
	if [ -n "$$USER" ] && [ "$$USER" != "None" ]; then \
		echo "  aws iam create-access-key --user-name $$USER $(if $(AWS_PROFILE),--profile $(AWS_PROFILE),)"; \
	else \
		echo "  Attach $$(terraform -chdir=$(INFRA_DIR) output -raw tableau_policy_arn) to your IAM user first."; \
	fi

.PHONY: test
test: validate seed-dry-run ## Run local validation checks (Terraform + seed dry-run)
	@echo "Local checks passed."

.PHONY: clean
clean: ## Remove local build artifacts
	rm -rf $(INFRA_DIR)/.terraform/build
	rm -rf $(SEED_DIR)/.venv
	rm -rf scripts/__pycache__ seed-data/__pycache__
