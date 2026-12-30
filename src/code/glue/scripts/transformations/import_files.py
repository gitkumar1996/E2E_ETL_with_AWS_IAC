# Business logic layer
from datetime import datetime, timezone
from pathlib import Path
from utils.logger import Logger
from utils.spark_utils import read_csv
from pyspark.sql.functions import *

def read_all_input_csvs(bucket_name: str, logger: Logger) -> None:
    # Mirror the ingestion Lambda's key layout: it lands files under
    # attendance/raw/dt=<today UTC>/. Read the same partition each run.
    dt = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    data_dir = f"s3://{bucket_name}/attendance/raw/dt={dt}/"
    files = [
        "shift.csv",
        "organization_level_settings.csv",
        "organization.csv",
        "leave.csv",
        "holiday_calendar.csv",
        "employee_punch.csv",
        "employee.csv",
        "default_rules.csv",
    ]

    dataframes = {}
    for f_name in files:
        dataset_name = f_name.split(".")[0]
        # file_path = data_dir / f_name
        file_path = data_dir + f_name
        logger("INFO", file_path)
        try:
            dataframes[dataset_name] = read_csv(str(file_path))
        except Exception as e:
            logger("ERROR", f"Exception occured!")
            logger("ERROR", e)
    return dataframes

def data_preprocessing(logger, dataframes):
    # Handling employee punch
    employee_punch = dataframes["employee_punch"].withColumn(
        "Punch_TS",
        to_timestamp(
            concat(
                col("Punch_Date"), 
                lit(" "), 
                col("Punch_Time")
            )
        )
    )
    dataframes["employee_punch"] = employee_punch

    # Handling employee
    employee = dataframes["employee"].withColumns(
        {
            "Date_Of_Joining":
                to_date(col("Date_Of_Joining"), "yyyy-MM-dd"),
            "Date_of_Birth":
                to_date(col("Date_of_Birth"), "yyyy-MM-dd"),
            "Date_Of_Anniversary":
                to_date(col("Date_Of_Anniversary"), "yyyy-MM-dd")
        }
    )
    dataframes["employee"] = employee

    # Handling Holiday
    holiday_calendar = dataframes["holiday_calendar"].withColumn(
        "Holiday_Date",
        to_date(col("Holiday_Date"), "yyyy-MM-dd")
    )
    dataframes["holiday_calendar"] = holiday_calendar

    # Handle Leave
    leave = dataframes["leave"].withColumns(
        {
            "Leave_Start_Date":
                to_date(col("Leave_Start_Date"), "yyyy-MM-dd"),
            "Leave_End_Date":
                to_date(col("Leave_End_Date"), "yyyy-MM-dd") 
        }
    )
    dataframes["leave"] = leave

    # Handling Shift
    shift = dataframes["shift"].withColumns(
        {
            "Shift_Start_Date":
                to_date(col("Shift_Start_Date"), "yyyy-MM-dd"),
            "Shift_End_Date":
                to_date(col("Shift_End_Date"), "yyyy-MM-dd")
        }
    )
    dataframes["shift"] = shift

    # Return the pre-processed dataframes
    return dataframes
