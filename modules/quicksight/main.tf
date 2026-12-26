locals {
  db = var.glue_database_name

  owner_dataset_actions = [
    "quicksight:DescribeDataSet", "quicksight:DescribeDataSetPermissions", "quicksight:PassDataSet",
    "quicksight:DescribeIngestion", "quicksight:ListIngestions", "quicksight:UpdateDataSet",
    "quicksight:DeleteDataSet", "quicksight:CreateIngestion", "quicksight:CancelIngestion",
    "quicksight:UpdateDataSetPermissions",
  ]
  owner_dashboard_actions = [
    "quicksight:DescribeDashboard", "quicksight:ListDashboardVersions", "quicksight:UpdateDashboardPermissions",
    "quicksight:QueryDashboard", "quicksight:UpdateDashboard", "quicksight:DeleteDashboard",
    "quicksight:DescribeDashboardPermissions", "quicksight:UpdateDashboardPublishedVersion",
  ]

  # One dataset per business view. Athena SQL runs against the Glue tables.
  datasets = {
    repeat_caller_activity = {
      name = "Repeat caller activity"
      sql  = <<-SQL
        SELECT dt,
               dynamodb.keys.phonenumber.s AS caller_hash,
               max(try_cast(dynamodb.newimage.numberofcalls.n AS integer)) AS max_calls_in_window,
               count_if(dynamodb.newimage.blockeduntil.n IS NOT NULL) AS block_events
        FROM "${local.db}"."repeat_caller"
        WHERE eventname IN ('INSERT', 'MODIFY')
        GROUP BY 1, 2
      SQL
      columns = {
        dt                  = "STRING"
        caller_hash         = "STRING"
        max_calls_in_window = "INTEGER"
        block_events        = "INTEGER"
      }
    }
    problem_resolution = {
      name = "Problem resolution"
      sql  = <<-SQL
        SELECT dt,
               coalesce(attributes['Intent'], 'unknown') AS intent,
               coalesce(attributes['AiResolved'], 'false') AS ai_resolved,
               coalesce(attributes['Escalated'], 'false') AS escalated,
               count(*) AS contacts,
               avg(date_diff('second', from_iso8601_timestamp(initiationtimestamp), from_iso8601_timestamp(disconnecttimestamp))) AS avg_duration_seconds
        FROM "${local.db}"."ctr"
        WHERE initiationmethod = 'INBOUND'
        GROUP BY 1, 2, 3, 4
      SQL
      columns = {
        dt                   = "STRING"
        intent               = "STRING"
        ai_resolved          = "STRING"
        escalated            = "STRING"
        contacts             = "INTEGER"
        avg_duration_seconds = "DECIMAL"
      }
    }
    escalation = {
      name = "Escalation"
      sql  = <<-SQL
        SELECT dt,
               lpad(cast(hour(from_iso8601_timestamp(initiationtimestamp)) AS varchar), 2, '0') AS hour_of_day,
               coalesce(attributes['InHours'], 'unknown') AS in_hours,
               coalesce(attributes['Intent'], 'unknown') AS intent,
               count(*) AS contacts,
               count_if(attributes['Escalated'] = 'true') AS escalated_contacts
        FROM "${local.db}"."ctr"
        WHERE initiationmethod = 'INBOUND'
        GROUP BY 1, 2, 3, 4
      SQL
      columns = {
        dt                 = "STRING"
        hour_of_day        = "STRING"
        in_hours           = "STRING"
        intent             = "STRING"
        contacts           = "INTEGER"
        escalated_contacts = "INTEGER"
      }
    }
  }

  # One bar chart per sheet.
  visuals = {
    repeat_caller_activity = {
      title    = "Blocked repeat callers per day"
      category = "dt"
      value    = "block_events"
      color    = null
    }
    problem_resolution = {
      title    = "Contacts by intent and AI resolution"
      category = "intent"
      value    = "contacts"
      color    = "ai_resolved"
    }
    escalation = {
      title    = "Escalated contacts by hour of day"
      category = "hour_of_day"
      value    = "escalated_contacts"
      color    = "in_hours"
    }
  }
}

resource "aws_quicksight_data_source" "athena" {
  data_source_id = "${var.name_prefix}-athena"
  name           = "${var.name_prefix} Athena"
  type           = "ATHENA"

  parameters {
    athena {
      work_group = var.athena_workgroup_name
    }
  }

  permission {
    principal = var.principal_arn
    actions = [
      "quicksight:DescribeDataSource", "quicksight:DescribeDataSourcePermissions", "quicksight:PassDataSource",
      "quicksight:UpdateDataSource", "quicksight:DeleteDataSource", "quicksight:UpdateDataSourcePermissions",
    ]
  }
}

resource "aws_quicksight_data_set" "this" {
  for_each    = local.datasets
  data_set_id = "${var.name_prefix}-${replace(each.key, "_", "-")}"
  name        = "${var.name_prefix} ${each.value.name}"
  import_mode = "DIRECT_QUERY"

  physical_table_map {
    physical_table_map_id = each.key
    custom_sql {
      data_source_arn = aws_quicksight_data_source.athena.arn
      name            = each.key
      sql_query       = each.value.sql

      dynamic "columns" {
        for_each = each.value.columns
        content {
          name = columns.key
          type = columns.value
        }
      }
    }
  }

  permissions {
    principal = var.principal_arn
    actions   = local.owner_dataset_actions
  }
}

resource "aws_quicksight_dashboard" "this" {
  dashboard_id        = "${var.name_prefix}-contact-centre"
  name                = "${var.name_prefix} contact centre"
  version_description = "Managed by Terraform"

  definition {
    dynamic "data_set_identifiers_declarations" {
      for_each = local.datasets
      content {
        identifier   = data_set_identifiers_declarations.key
        data_set_arn = aws_quicksight_data_set.this[data_set_identifiers_declarations.key].arn
      }
    }

    dynamic "sheets" {
      for_each = local.visuals
      content {
        sheet_id = sheets.key
        title    = local.datasets[sheets.key].name

        visuals {
          bar_chart_visual {
            visual_id = "${sheets.key}-bar"

            title {
              format_text {
                plain_text = sheets.value.title
              }
            }

            chart_configuration {
              orientation = "VERTICAL"

              field_wells {
                bar_chart_aggregated_field_wells {
                  category {
                    categorical_dimension_field {
                      field_id = "${sheets.key}-category"
                      column {
                        data_set_identifier = sheets.key
                        column_name         = sheets.value.category
                      }
                    }
                  }

                  values {
                    numerical_measure_field {
                      field_id = "${sheets.key}-value"
                      column {
                        data_set_identifier = sheets.key
                        column_name         = sheets.value.value
                      }
                      aggregation_function {
                        simple_numerical_aggregation = "SUM"
                      }
                    }
                  }

                  dynamic "colors" {
                    for_each = sheets.value.color == null ? [] : [sheets.value.color]
                    content {
                      categorical_dimension_field {
                        field_id = "${sheets.key}-color"
                        column {
                          data_set_identifier = sheets.key
                          column_name         = colors.value
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  permissions {
    principal = var.principal_arn
    actions   = local.owner_dashboard_actions
  }
}
