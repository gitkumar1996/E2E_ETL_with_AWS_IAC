import sys
import logging
from awsglue.utils import getResolvedOptions

class Logger:
    def __init__(self):
        # 1. Customise logging levels (Map WARNING -> WARN)
        logging.addLevelName(logging.WARNING, "WARN")
        
        # 2. Setup the internal logger instance
        self._logger = logging.getLogger("ProjectUtilityLogger")
        self._logger.setLevel(logging.DEBUG)
        
        # Prevent adding duplicate handlers if re-instantiated
        if not self._logger.handlers:
            # Note: For Glue, it's best to include milliseconds or rely on CloudWatch timestamps, 
            # but we keep your preferred format below:
            formatter = logging.Formatter(
                fmt='[%(levelname)s] [%(asctime)s] [%(funcName)s] %(message)s',
                datefmt='%Y-%m-%d %H:%M'
            )
            
            # Console/Stream Handler (Directs logs to standard out, which Glue forwards to CloudWatch)
            console_handler = logging.StreamHandler(sys.stdout)
            console_handler.setFormatter(formatter)
            self._logger.addHandler(console_handler)

    def __call__(self, level: str, message: str):
        """Allows calling the object directly like: log('INFO', 'message')"""
        # Map input level string to Python standard logging levels
        level_map = {
            "DEBUG": logging.DEBUG,
            "INFO": logging.INFO,
            "WARN": logging.WARNING,
            "ERROR": logging.ERROR
        }
        log_level = level_map.get(level.upper(), logging.INFO)
        
        # Glue environments add wrappers; stacklevel=2 ensures the correct calling function name is printed
        self._logger.log(log_level, message, stacklevel=2)
