# ------------------------------------------------------------------------------
# Mode A: Demo/Test multi-table mode (create_sample_tables = true)
# Non-key business attributes are stored as schemaless items; only keys and
# index attributes are declared in Terraform.
# ------------------------------------------------------------------------------

resource "aws_dynamodb_table" "customers" {
  count = var.create_sample_tables ? 1 : 0

  name         = local.sample_table_names.customers
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "customer_id"

  attribute {
    name = "customer_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection_enabled

  tags = merge(local.merged_tags, {
    Name        = local.sample_table_names.customers
    LogicalName = "customers"
  })
}

resource "aws_dynamodb_table" "products" {
  count = var.create_sample_tables ? 1 : 0

  name         = local.sample_table_names.products
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "product_id"

  attribute {
    name = "product_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection_enabled

  tags = merge(local.merged_tags, {
    Name        = local.sample_table_names.products
    LogicalName = "products"
  })
}

resource "aws_dynamodb_table" "orders" {
  count = var.create_sample_tables ? 1 : 0

  name         = local.sample_table_names.orders
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "order_id"

  attribute {
    name = "order_id"
    type = "S"
  }

  attribute {
    name = "customer_id"
    type = "S"
  }

  global_secondary_index {
    name = "customer_id-index"

    key_schema {
      attribute_name = "customer_id"
      key_type       = "HASH"
    }

    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection_enabled

  tags = merge(local.merged_tags, {
    Name        = local.sample_table_names.orders
    LogicalName = "orders"
  })
}

resource "aws_dynamodb_table" "order_items" {
  count = var.create_sample_tables ? 1 : 0

  name         = local.sample_table_names.order_items
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "order_id"
  range_key    = "line_item_id"

  attribute {
    name = "order_id"
    type = "S"
  }

  attribute {
    name = "line_item_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection_enabled

  tags = merge(local.merged_tags, {
    Name        = local.sample_table_names.order_items
    LogicalName = "order_items"
  })
}

resource "aws_dynamodb_table" "payments" {
  count = var.create_sample_tables ? 1 : 0

  name         = local.sample_table_names.payments
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "payment_id"

  attribute {
    name = "payment_id"
    type = "S"
  }

  attribute {
    name = "order_id"
    type = "S"
  }

  global_secondary_index {
    name = "order_id-index"

    key_schema {
      attribute_name = "order_id"
      key_type       = "HASH"
    }

    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection_enabled

  tags = merge(local.merged_tags, {
    Name        = local.sample_table_names.payments
    LogicalName = "payments"
  })
}

resource "aws_dynamodb_table" "inventory_events" {
  count = var.create_sample_tables ? 1 : 0

  name         = local.sample_table_names.inventory_events
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "product_id"
  range_key    = "event_timestamp"

  attribute {
    name = "product_id"
    type = "S"
  }

  attribute {
    name = "event_timestamp"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection_enabled

  tags = merge(local.merged_tags, {
    Name        = local.sample_table_names.inventory_events
    LogicalName = "inventory_events"
  })
}

# ------------------------------------------------------------------------------
# Mode C: Create single custom table (create_sample_tables = false, create_dynamodb_table = true)
# Customize hash_key and range_key variables for your schema.
# ------------------------------------------------------------------------------

resource "aws_dynamodb_table" "custom" {
  count = !var.create_sample_tables && var.create_dynamodb_table ? 1 : 0

  name         = var.dynamodb_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = var.dynamodb_hash_key
  range_key    = var.dynamodb_range_key

  attribute {
    name = var.dynamodb_hash_key
    type = "S"
  }

  dynamic "attribute" {
    for_each = var.dynamodb_range_key != null ? [var.dynamodb_range_key] : []
    content {
      name = attribute.value
      type = "S"
    }
  }

  point_in_time_recovery {
    enabled = true
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection_enabled

  tags = merge(local.merged_tags, {
    Name = var.dynamodb_table_name
  })
}

# ------------------------------------------------------------------------------
# Mode B: Reference existing table (not managed by Terraform)
# Ensure PITR is already enabled on the existing table before running exports.
# ------------------------------------------------------------------------------

data "aws_dynamodb_table" "existing" {
  count = !var.create_sample_tables && !var.create_dynamodb_table && var.dynamodb_table_name != "" ? 1 : 0
  name  = var.dynamodb_table_name
}
