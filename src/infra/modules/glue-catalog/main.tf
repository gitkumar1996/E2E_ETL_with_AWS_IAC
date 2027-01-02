# ---------------------------------------------------------------------------
# Glue catalog exposure of the processed attendance output.
#
# AWS Glue provides one implicit Data Catalog per account per region; there is
# no nameable "catalog" resource. The requested catalog identity
# (<region>-<env>-attendance) is therefore carried as the catalog-level
# description/tag on the database and table created inside the account's
# catalog. Env scoping lives on that catalog identity while database and table
# names stay stable, so downstream consumers switch catalogs without renaming.
# The database additionally carries an -<env> suffix because the implicit
# catalog is not a distinct addressable entity per environment.
# Caveat recorded in KIRO.md: qa/prod states in the SAME account-region would
# collide on these unprefixed names; they need their own account/region or a
# revisit of the catalog layer.
#
# Schema mirrors the Glue job's final dataframe (see
# src/code/glue/scripts/transformations/calculations.py): timestamps and the
# shift date keep their temporal types; duration columns are HH:MM strings
# because the job converts them before writing. Physical layout is Parquet
# under attendance/output/, hive-partitioned by org_id and shift_date via the
# job's .partitionBy("org_id","shift_date"); those two columns are declared
# as partition keys (not storage columns) per Hive convention.
# ---------------------------------------------------------------------------

locals {
  catalog_name  = "${var.aws_region}-${var.env}-${var.catalog_service_name}"
  database_name = "${var.database_service_name}-${var.env}"
  table_name    = var.table_service_name

  table_location = "s3://${var.data_bucket_name}/${var.output_data_prefix}"
}

resource "aws_glue_catalog_database" "attendance" {
  name        = local.database_name
  description = "Attendance system database inside catalog ${local.catalog_name} (${var.env})."

  tags = {
    Name        = local.database_name
    CatalogName = local.catalog_name
  }
}

resource "aws_glue_catalog_table" "attendance_status" {
  database_name = aws_glue_catalog_database.attendance.name
  name          = local.table_name
  table_type    = "EXTERNAL_TABLE"
  description   = "Per-employee, per-date attendance status output in catalog ${local.catalog_name} (${var.env})."

  storage_descriptor {
    location      = local.table_location
    input_format  = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"

    ser_de_info {
      serialization_library = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"
      parameters = {
        "serialization.format" = "1"
      }
    }

    columns {
      name = "employee_id"
      type = "string"
    }
    columns {
      name    = "punch_in_time"
      type    = "timestamp"
      comment = "First valid punch of the shift."
    }
    columns {
      name    = "punch_out_time"
      type    = "timestamp"
      comment = "Last valid punch; null for single-punch cases."
    }
    columns {
      name = "shift_type"
      type = "string"
    }
    columns {
      name = "shift_start_time"
      type = "timestamp"
    }
    columns {
      name = "shift_end_time"
      type = "timestamp"
    }
    columns {
      name = "effective_shift_start_time"
      type = "timestamp"
    }
    columns {
      name = "effective_shift_end_time"
      type = "timestamp"
    }
    columns {
      name = "grace_period"
      type = "string"
    }
    columns {
      name = "effective_time_spent"
      type = "string"
    }
    columns {
      name = "shift_duration"
      type = "string"
    }
    columns {
      name = "half_day_shift_duration"
      type = "string"
    }
    columns {
      name = "effective_shift_duration"
      type = "string"
    }
    columns {
      name = "effective_half_day_shift_duration"
      type = "string"
    }
    columns {
      name = "single_punch_orgs"
      type = "int"
    }
    columns {
      name = "is_single_punch_enabled"
      type = "boolean"
    }
    columns {
      name = "attendance_status"
      type = "string"
    }
  }

  partition_keys {
    name = "org_id"
    type = "string"
  }
  partition_keys {
    name = "shift_date"
    type = "date"
  }
}
