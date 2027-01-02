import sys
import traceback
from awsglue.transforms import *
from awsglue.utils import getResolvedOptions
from pyspark.context import SparkContext
from awsglue.context import GlueContext
from awsglue.job import Job

from utils.logger import Logger
from transformations.import_files import read_all_input_csvs, data_preprocessing
from transformations.calculations import calculate_attendance_status

## @params: [JOB_NAME, bucket-name]
# Note: getResolvedOptions converts hyphens to underscores in the returned
# dict, so --bucket-name is accessed as args['bucket_name'].
args = getResolvedOptions(sys.argv, ['JOB_NAME', 'bucket-name'])

sc = SparkContext()
glueContext = GlueContext(sc)
spark = glueContext.spark_session
job = Job(glueContext)
job.init(args['JOB_NAME'], args)


def main():
    logger = Logger()
    logger("INFO", "Attendance Tracker starting...")

    try:
        bucket_name = args['bucket_name']
        logger("INFO", f"Bucket: {bucket_name}")

        logger("INFO", "Step-1: Read input files...")
        dataframes = read_all_input_csvs(bucket_name, logger)

        logger("INFO", "Step-2: Data preparation step...")
        dataframes = data_preprocessing(logger, dataframes)

        logger("INFO", "Step-3: Begin attendance status calculations...")
        final_status_df = calculate_attendance_status(logger, dataframes)
        final_status_df.show(truncate=False)

        final_output_path = f"s3://{bucket_name}/attendance/output/"
        final_status_df.write.partitionBy("org_id", "shift_date").mode("overwrite").save(final_output_path)

        logger("INFO", "Attendance Tracker completed successfully.")

    except Exception as e:
        logger("ERROR", f"Attendance Tracker failed: {type(e).__name__}: {e}")
        logger("ERROR", traceback.format_exc())
        raise


main()

job.commit()
