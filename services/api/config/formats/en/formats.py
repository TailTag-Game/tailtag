"""Date formats for Django-rendered pages, which today means the admin console.

Plain dates use the US format MM-DD-YYYY. Timestamps are in UTC and keep the
ISO 8601 format. ISO dates stay accepted as input after the US format. The DRF
API keeps its own ISO 8601 formats.
"""

DATE_FORMAT = "m-d-Y"
SHORT_DATE_FORMAT = "m-d-Y"
DATETIME_FORMAT = "c"
SHORT_DATETIME_FORMAT = "c"
DATE_INPUT_FORMATS = ["%m-%d-%Y", "%Y-%m-%d"]
