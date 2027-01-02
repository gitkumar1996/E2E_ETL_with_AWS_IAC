from utils.logger import Logger
from pyspark.sql import DataFrame
from pyspark.sql.functions import *
from pyspark.sql.window import Window
from pyspark.sql.types import NumericType

# Shift dataframe enrichment
def enrich_shift(shift: DataFrame) -> DataFrame:
    shift_df = shift.withColumn(
        "Shift_Date",
        explode(
            sequence(col("Shift_Start_Date"), col("Shift_End_Date"), expr("INTERVAL 1 DAY"))
        )
    ).withColumnRenamed(
        "Shift_Start_Time",
        "Start_time"
    ).withColumnRenamed(
        "Shift_End_Time", 
        "End_Time"
    ).withColumn(
        "Shift_Start_Time",
        to_timestamp(
            concat(
                col("Shift_Date"), 
                lit(" "), 
                col("Start_time")
            )
        )
    ).withColumn(
        "Shift_End_Time",
        to_timestamp(
            concat(
                # date +1 when the Night Shift ends
                when(
                    col("Shift_Type") == "Night Shift",
                    to_date(col("Shift_Date")) + 1
                ).otherwise(col("Shift_Date")),
                lit(" "),
                col("End_Time")
            )
        )
    ).select(
        "Shift_ID", 
        "Org_ID", 
        "Employee_ID", 
        "Shift_Type", 
        "Shift_Date",
        "Shift_Start_Time", 
        "Shift_End_Time", 
        # "Start_Time", 
        # "End_Time"
    )

    return shift_df


# Effective shift for all employees
def calculate_effective_shift_for_employees(shift_df, organization_level_settings):
    return shift_df.join(
        organization_level_settings,
        ["Org_Id"],
        "left"
    ).withColumn(
        "Effective_Shift_Start_Time",
        to_timestamp(unix_timestamp("Shift_Start_Time") - (
            (split(col("Buffer_In_Time"), ":").getItem(0).cast("int") * 3600) + 
            (split(col("Buffer_In_Time"), ":").getItem(1).cast("int") * 60)
        ))
    ).withColumn(
        "Effective_Shift_End_Time",
        to_timestamp(unix_timestamp("Shift_End_Time") + (
            (split(col("Buffer_out_Time"), ":").getItem(0).cast("int") * 3600) + 
            (split(col("Buffer_out_Time"), ":").getItem(1).cast("int") * 60)
        ))
    ).select(
        'Org_ID', 'Shift_ID', 'Employee_ID', 'Shift_Type',
        'Shift_Date', 'Shift_Start_Time', 'Shift_End_Time',
        'Effective_Shift_Start_Time', 'Effective_Shift_End_Time',
        'Grace_Period', 'Is_Single_Punch_Enabled',
        'Is_Birthday_Enabled', 'Is_Anniversary_Enabled',
    )


# All attendance dates
def get_overall_shift_dates(effective_shift_df):
    return effective_shift_df.select("Shift_Date").agg(
        min("Shift_Date").alias("Min_date"), 
        max("Shift_Date").alias("Max_Date")
    ).withColumn(
        "Attendance_Date",
        explode(
                sequence(col("Min_date"), col("Max_Date"), expr("INTERVAL 1 DAY"))
        )
    ).select(
        "Attendance_Date"
    )


# Calculate missing dates for employees
def calculate_missing_dates_for_employees(
        *,
        effective_shift_df: DataFrame, 
        employee: DataFrame,
        employee_punch: DataFrame,
    ) -> DataFrame:
    # All attendance dates 
    overall_dates = get_overall_shift_dates(effective_shift_df)

    # creating refernce data for all possible attendance for all orgs and employees
    all_attendance_dates_df = employee.select("Org_Id", "Employee_Id").join(overall_dates)
    
    # Find out missing dates from employee punches
    missing_dates_df = all_attendance_dates_df.alias("a").join(
        employee_punch.select("Org_Id", "Employee_Id", "Punch_Date").distinct().alias("b"),
        (col("a.Org_Id") == col("b.Org_Id")) & (col("a.Employee_Id") == col("b.Employee_Id")) & (col("a.Attendance_Date") == col("b.Punch_date")),
        "left"
    ).where(
        col("Punch_Date").isNull()
    ).select("a.*", "Punch_Date")

    return missing_dates_df


# Identify valid punches
def identify_valid_punches(
        *,
        employee_punch: DataFrame,
        effective_shift_df: DataFrame
    ) -> DataFrame:
    return employee_punch.alias("a").join(
        effective_shift_df.alias("b"),
        (col("a.Org_ID") == col("b.Org_ID")) & (col("a.Employee_ID") == col("b.Employee_ID")), 
        "left"
    ).withColumn(
        "is_valid", 
        when(
            col("Punch_TS").between(col("Effective_Shift_Start_Time"), col("Effective_Shift_End_Time")), 
            lit(True)
        ).otherwise(lit(False))
    ).select("a.*", "is_valid", "Shift_Type", "Shift_Date", "Shift_Start_Time", "Shift_End_Time", "Effective_Shift_Start_Time", "Effective_Shift_End_Time", "Grace_Period")
        

# Create null punches for employees for their missing dates
def get_missing_punch_and_shift_df(
        *,
        missing_dates_df: DataFrame,
        effective_shift_df: DataFrame
    ) -> DataFrame:
    missing_punch_and_shift_df = missing_dates_df.select(
        lit(None).cast("integer").alias("ID"), 
        "Org_Id",
        "Employee_Id",
        col("Attendance_Date").cast("date").alias("Punch_Date"),
        lit(None).cast("string").alias("Punch_Time"),
        lit(None).cast("string").alias("Medium"),
        lit(None).cast("timestamp").alias("Punch_TS"),
        lit(True).cast("boolean").alias("Is_Valid"),
    ).alias("a").join(
        effective_shift_df.alias("b"),
        (col("a.Org_ID") == col("b.Org_ID")) & (col("a.Employee_ID") == col("b.Employee_ID")) & (col("a.Punch_Date") == col("b.Shift_Date"))
    ).select("a.*", "b.Shift_Type", "b.Shift_Date", "b.Shift_Start_Time", "b.Shift_End_Time", "b.Effective_Shift_Start_Time", "b.Effective_Shift_End_Time", "b.Grace_Period")

    return missing_punch_and_shift_df


# convert time to seconds
def get_time_calculation(
        *,
        stage_2_df: DataFrame
    ) -> DataFrame:
    win_spec = Window.partitionBy("Org_Id", "Employee_Id", "Shift_Date")
    
    return stage_2_df.withColumn(
        "Punch_In_Time",
        min("Punch_TS").over(win_spec)
    ).withColumn(
        "Punch_Out_Time", # Punch based calculation
        max(col("Punch_TS")).over(win_spec)
    ).withColumn(
        "Punch_Out_Time", # Single Punch scenario
        when(
            (col("Punch_In_Time") == col("Punch_Out_Time")) & (col("Punch_In_Time").isNotNull()),
            lit(None)
        ).otherwise(col("Punch_Out_Time"))
    ).select(
        'Org_ID', 'Employee_ID', 'Punch_In_Time', 'Punch_Out_Time',
        'Shift_Type', 'Shift_Date', 'Shift_Start_Time', 'Shift_End_Time',
        'Effective_Shift_Start_Time', 'Effective_Shift_End_Time',
        'Grace_Period',
    ).distinct().withColumn(
        "Effective_Time_Spent",
        (unix_timestamp("Punch_Out_Time") - unix_timestamp("Punch_In_Time"))
    ).withColumn(
        "Shift_Duration",
        (unix_timestamp("Shift_End_Time") - unix_timestamp("Shift_Start_Time"))
    ).withColumn(
        "Half_Day_Shift_Duration",
        (unix_timestamp("Shift_End_Time") - unix_timestamp("Shift_Start_Time"))/2 + 3600
    ).withColumn(
        "Effective_Shift_Duration",
        (
            col("Shift_Duration") - 
            (
                (split(col("Grace_Period"), ":").getItem(0).cast("int") * 3600) + 
                (split(col("Grace_Period"), ":").getItem(1).cast("int") * 60)
            )
        )
    ).withColumn(
        "Effective_Half_Day_Shift_Duration",
        col("Half_Day_Shift_Duration")
    ).withColumn(
        "Attendance_Status",
        when(
            col("Shift_Type") == "Week Off",
            lit("Week-Off")
        ).otherwise(
            when(
                col("Effective_Time_Spent") >= col("Effective_Shift_Duration"),
                lit("Present")
            ).when(
                col("Effective_Time_Spent") >= col("Effective_Half_Day_Shift_Duration"),
                lit("Half Day")
            ).otherwise(lit("Absent"))
        )
    )


# List of columns you want to convert
duration_cols = [
    'Effective_Time_Spent', 
    'Shift_Duration', 
    'Half_Day_Shift_Duration', 
    'Effective_Shift_Duration', 
    'Effective_Half_Day_Shift_Duration'
]

def convert_sec_to_hhmm(dataframe, col_name):
    # 1. Fallback to 0 if the value is NULL
    seconds_col = coalesce(col(col_name), lit(0))
    
    # 2. Only perform the math transformation if the underlying data is actually numeric
    if isinstance(dataframe.schema[col_name].dataType, NumericType):
        return dataframe.withColumn(
            col_name,
            concat_ws(
                ':',
                lpad(floor(seconds_col / 3600).cast('string'), 2, '0'),
                lpad(floor((seconds_col % 3600) / 60).cast('string'), 2, '0')
            )
        )
    else:
        # If it's already a string (e.g. from previous manipulations), handle cleanly
        return dataframe.withColumn(
            col_name,
            when(col(col_name).isNull(), lit("00:00")).otherwise(col(col_name))
        )


# Adjust Single Punch Configuration
def get_single_punch_enabled_org(
        *,
        organization_level_settings: DataFrame,
        stage_3_df: DataFrame
    ) -> DataFrame:
    single_punch_orgs_df = organization_level_settings.filter("Is_Single_Punch_Enabled = TRUE").select(
    col("Org_Id").alias("Single_Punch_Orgs"),
    col("Is_Single_Punch_Enabled")
    )

    return stage_3_df.join(
        single_punch_orgs_df,
        col("Org_Id") == col("Single_Punch_Orgs"),
        "left"
    ).withColumn(
        "Attendance_Status",
        when(
            (col("Is_Single_Punch_Enabled") == True) & (col("Shift_Type") != "Week Off") & (col("Punch_In_Time").isNotNull()),
            lit("Present")
        ).otherwise(col("Attendance_Status"))
    )


# Adjusting attendance for Special Executives
def identify_special_executives(
        *,
        stage_4_df: DataFrame,
        default_rules: DataFrame
    ) -> DataFrame:
    return stage_4_df.alias("a").join(
        default_rules.withColumnRenamed("Org_ID", "org_Id_1").alias("b"),
        (col("Org_Id") == col("Org_Id_1")) & (col("Employee_Id") == col("Special_Executive_ID")),
        "left"
    ).withColumn(
        "Attendance_Status",
        when(
            (col("Shift_Type") != "Week Off") & (col("Org_Id") == col("Org_Id_1")) & (col("Employee_Id") == col("Special_Executive_ID")), 
            lit("Present")
        ).otherwise(col("Attendance_Status"))
    ).select("a.*", "Attendance_Status"
    ).drop("org_Id_1", "Special_Executive_ID"
    )


# Identify holiday as per Organizations
def identify_holidays(
        *,
        stage_5_df: DataFrame, 
        holiday_calendar: DataFrame
    ) -> DataFrame:
    return stage_5_df.alias("a").join(
        holiday_calendar.withColumnRenamed("Org_ID", "org_Id_1").alias("b"),
        (col("Org_Id") == col("Org_Id_1")) & (col("Shift_Date") == col("Holiday_Date")),
        "left"
    ).withColumn(
        "Attendance_Status",
        when(
            (col("Org_Id") == col("Org_Id_1")) & (col("Shift_Date") == col("Holiday_Date")), 
            lit("Holiday")
        ).otherwise(col("Attendance_Status"))
    ).select("a.*", "Attendance_Status")


# Adjust attendance for Occassions
def get_birthday(
        *,
        organization_level_settings: DataFrame,
        employee: DataFrame,
        stage_6_df: DataFrame
    ) -> DataFrame:
    bday_df = organization_level_settings.filter("Is_BirthDay_Enabled == TRUE")
    bday_orgs = bday_df.select("Org_Id").distinct().collect()

    bday_orgs = [row[0] for row in bday_orgs]
    emp_bday_df = employee.select(
        "Org_Id", "Employee_Id", "Date_Of_Birth", "Date_Of_Anniversary"
    ).filter(
        col("Org_Id").isin(bday_orgs)
    ).select(
        col("Org_Id").alias("Org_Id_1"),
        col("Employee_Id").alias("Employee_Id_1"),
        col("Date_Of_Birth").alias("Ocassion_Date"),
        lit("Birthday").alias("Ocassion")
    )

    return stage_6_df.alias("a").join(
        emp_bday_df.alias("b"),
        (col("Org_Id") == col("Org_Id_1")) & (col("Employee_Id") == col("Employee_Id_1")) & (substring(col("Shift_Date"), 5, 9) == substring(col("Ocassion_Date"), 5, 9)),
        "left"
    ).withColumn(
        "Attendance_Status",
        when(
            (col("Shift_Type") != "Week Off") & (substring(col("Shift_Date"), 5, 9) == substring(col("Ocassion_Date"), 5, 9)),
            concat_ws(" - ", col("Attendance_Status"), col("Ocassion"))
        ).otherwise(col("Attendance_Status"))
    ).select("a.*", "Attendance_Status")


def get_anniversaries(
        *,
        organization_level_settings: DataFrame,
        employee: DataFrame,
        stage_7_df: DataFrame
    ) -> DataFrame:
    anniv_df = organization_level_settings.filter("Is_Anniversary_Enabled == TRUE")
    anniv_orgs = anniv_df.select("Org_Id").distinct().collect()

    anniv_orgs = [row[0] for row in anniv_orgs]
    emp_anniv_df = employee.select(
        "Org_Id", "Employee_Id", "Date_Of_Birth", "Date_Of_Anniversary"
    ).filter(
        col("Org_Id").isin(anniv_orgs)
    ).select(
        col("Org_Id").alias("Org_Id_1"),
        col("Employee_Id").alias("Employee_Id_1"),
        col("Date_Of_Anniversary").alias("Ocassion_Date"),
        lit("Anniversary").alias("Ocassion")
    )

    return stage_7_df.alias("a").join(
        emp_anniv_df.alias("b"),
        (col("Org_Id") == col("Org_Id_1")) & (col("Employee_Id") == col("Employee_Id_1")) & (substring(col("Shift_Date"), 5, 9) == substring(col("Ocassion_Date"), 5, 9)),
        "left"
    ).withColumn(
        "Attendance_Status",
        when(
            (col("Shift_Type") != "Week Off") & (substring(col("Shift_Date"), 5, 9) == substring(col("Ocassion_Date"), 5, 9)),
            concat_ws(" - ", col("Attendance_Status"), col("Ocassion"))
        ).otherwise(col("Attendance_Status"))
    ).select("a.*", "Attendance_Status")


# Apply leaves to employee
def apply_leaves(
        *,
        stage_8_df: DataFrame,
        leave: DataFrame
    ) -> DataFrame:
    leave_df = leave.select(
    "Org_Id", "Employee_Id", "Leave_Start_Date", "Leave_End_Date", "Leave_Type"
    ).withColumnRenamed("Org_ID", "Org_ID_1"
    ).withColumnRenamed("Employee_ID", "Employee_ID_1"    
    ).withColumn("Leave_Date",
        explode(
            sequence(col("Leave_Start_Date"), col("Leave_End_Date"), expr("INTERVAL 1 DAY"))
        )
    ).select("Org_ID_1", "Employee_ID_1", "Leave_Type", "Leave_Date")

    return stage_8_df.alias("a").join(
        leave_df.alias("b"),
        (col("Org_ID") == col("Org_ID_1")) &
        (col("Employee_ID") == col("Employee_ID_1")) &
        (col("Shift_Date") == col("Leave_Date")), "left"
    ).withColumn(
        "Attendance_Status",
            when(
                (
                    (col("Shift_Date") == col("Leave_Date")) &
                    (col("Leave_Type") == "Full Day Leave")
                )
                ,lit("Full Day Leave")
            ).when(
                (
                    col("Leave_Type") == "Half Day Leave") & 
                    (col("Effective_Time_Spent") >= col("Effective_Half_Day_Shift_Duration")
                )
                ,concat_ws(" - ", col("Attendance_Status") ,lit("Half Day Leave"))
            ).when(
                (
                    col("Leave_Type") == "Half Day Leave") & 
                    (col("Effective_Time_Spent") < col("Effective_Half_Day_Shift_Duration")
                )
                ,lit("Absent")
            ).otherwise(
                col("Attendance_Status")
            )
    ).select("a.*", "Attendance_Status")


# Verify output from previous dataframe
def verification_from_previous_stage(
        *,
        df1: DataFrame,
        df2: DataFrame,
    ) -> DataFrame:
    return df1.select("Org_Id", "Employee_Id", "Shift_Date", "Shift_Type","Attendance_Status").alias("a").join(
        df2.withColumnRenamed("Shift_Type", "Shift_Type_New")
        .withColumnRenamed("Attendance_Status", "Attendance_Status_New"),
        ["Org_Id", "Employee_Id", "Shift_Date"],
        "left"
    ).where(
        "Attendance_Status <> Attendance_Status_New"
    ).select("Org_Id", "Employee_Id", "Shift_Date", "Shift_Type", "Attendance_Status", "Attendance_Status_New")


# Calculate attendance
def calculate_attendance_status(logger: Logger, dataframes: dict[DataFrame]) -> DataFrame:
    # Unpack all dataframes
    shift                       = dataframes["shift"]
    organization_level_settings = dataframes["organization_level_settings"]
    organization                = dataframes["organization"]
    leave                       = dataframes["leave"]
    holiday_calendar            = dataframes["holiday_calendar"]
    employee_punch              = dataframes["employee_punch"]
    employee                    = dataframes["employee"]
    default_rules               = dataframes["default_rules"]

    # Enrich shift dataframe with details
    shift_df = enrich_shift(shift)

    # Effective shift for all employees
    effective_shift_df = calculate_effective_shift_for_employees(shift_df, organization_level_settings)

    # Identify dates for which employee punch is missing
    missing_dates_df = calculate_missing_dates_for_employees(
        effective_shift_df=effective_shift_df, 
        employee_punch=employee_punch,
        employee=employee,
    )

    # Create null punches for employees for their missing dates
    missing_punch_and_shift_df = get_missing_punch_and_shift_df(
        missing_dates_df=missing_dates_df,
        effective_shift_df=effective_shift_df
    )

    # Stage-1: Identify the valid punches for all employees for all dates
    stage_1_df = identify_valid_punches(
            employee_punch=employee_punch,
            effective_shift_df=effective_shift_df
    )

    # Stage-2: Collate all valid punches and missing/NULL punches
    stage_2_df = stage_1_df.filter("Is_Valid = TRUE").unionAll(missing_punch_and_shift_df)
    # stage_2_df.filter("Org_ID = 1 and Employee_ID = 1").orderBy("Shift_Date").show(5, truncate=False)


    # My work:
    # Stage-3: Punch based calculations
    stage_3_df = get_time_calculation(
        stage_2_df=stage_2_df
    )

    for c in duration_cols:
        stage_3_df = convert_sec_to_hhmm(stage_3_df, c)

    # stage_3_df.filter("Org_ID = 1 and Employee_ID = 1").orderBy("Shift_Date").show(5, truncate=False)
    # stage_3_df.orderBy('Org_ID','Employee_ID','Shift_Date').show(5, truncate=False)


    # Stage-4: Adjusting for Orgs with Single Punch Configuration
    stage_4_df = get_single_punch_enabled_org(
        organization_level_settings=organization_level_settings,
        stage_3_df= stage_3_df
    )

    # Stage-5: Identifying Special Executives
    stage_5_df = identify_special_executives(
        stage_4_df=stage_4_df,
        default_rules=default_rules
    )

    # Stage-6: Adjust Holidays
    stage_6_df = identify_holidays(
        stage_5_df=stage_5_df,
        holiday_calendar=holiday_calendar 
    )

    # Stage-7: Identify birthday of employee
    stage_7_df = get_birthday(
        organization_level_settings=organization_level_settings,
        employee=employee,
        stage_6_df=stage_6_df
    )

    # Stage-8: Identify Anniversary of employee
    stage_8_df = get_anniversaries(
        organization_level_settings=organization_level_settings,
        employee=employee,
        stage_7_df=stage_7_df
    )

    # Stage-9: Applying leaves to employee
    stage_9_df = apply_leaves(
        leave=leave,
        stage_8_df=stage_8_df
    )

    verify = verification_from_previous_stage(
        df1=stage_8_df,
        df2=stage_9_df,
    )
    # verify.show(5, truncate=False)

    stage_9_df.explain()
    return stage_9_df

