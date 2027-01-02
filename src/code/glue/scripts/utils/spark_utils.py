from pyspark.sql import SparkSession
from pyspark.sql import DataFrame

# Get or Create SparkSession object
def get_spark_session():
    return  (
        SparkSession
        .builder
        .master("local[3]")
        .config("spark.sql.legacy.timeParserPolicy", "LEGACY")
        .getOrCreate()
    )

# Close SparkSession
def close_spark_session():
    spark = get_spark_session()
    spark.stop()


# Read CSVs as Dataframe
def read_csv(path: str) -> DataFrame:
    spark = get_spark_session()
    return (
        spark
            .read
            .format("csv")
            .option("header", "true")
            .option("inferSchema", "true")
            .load(path)
    )

# Write output to path
def write_to_file(df: DataFrame, path: str, num_partitions=1) -> None:
    if num_partitions == 1:
        df.coalesce(num_partitions).write.path(path)
    else:
        df.repartition(num_partitions).write.path(path)