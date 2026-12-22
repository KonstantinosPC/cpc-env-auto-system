import mysql.connector


class mysql_object:
    def __init__(
        self,
        ip_address="localhost",
        port=3306,
        user="root",
        passwd=""
    ):
        self.ip = ip_address
        self.port = int(port)
        self.user = user
        self.passwd = passwd

        # Connection objects
        self.mydb = None
        self.cursor = None

        # Database state
        self.database = None

    def connect(self, db=None, allow_local_infile=False):

        try:
            self.mydb = mysql.connector.connect(
                host=self.ip,
                port=self.port,
                user=self.user,
                passwd=self.passwd,
                database=db,
                allow_local_infile=allow_local_infile
            )

            self.cursor = self.mydb.cursor()
            self.database = db

            return True

        except mysql.connector.Error as err:
            print(f"MySQL Connection Error: {err}")
            return False

    def close(self):

        if self.cursor is not None:
            self.cursor.close()
            self.cursor = None

        if self.mydb is not None:
            if self.mydb.is_connected():
                self.mydb.close()

            self.mydb = None

        self.database = None

    def is_connected(self):

        return (
            self.mydb is not None
            and self.mydb.is_connected()
        )


    def show_databases(self):

        self._check_connection()

        self.cursor.execute("SHOW DATABASES")

        return self.cursor.fetchall()

    def select_database(self, database):

        self._check_connection()

        if not database:
            raise ValueError("Database name cannot be empty")

        if not database.replace("_", "").isalnum():
            raise ValueError("Invalid database name")

        self.cursor.execute(f"USE `{database}`")

        self.database = database

        return True

    def show_tables(self, database=None):

        self._check_connection()

        database = database or self.database

        if not database:
            raise ValueError("You need to select a database")

        if not database.replace("_", "").isalnum():
            raise ValueError("Invalid database name")

        self.cursor.execute(f"SHOW TABLES FROM `{database}`")

        return self.cursor.fetchall()


    def search(self, table, query=None, params=None):

        self._check_connection()

        if not table.replace("_", "").isalnum():
            raise ValueError("Invalid table name")

        sql = f"SELECT * FROM `{table}`"

        if query:
            sql += f" WHERE {query}"

        self.cursor.execute(sql, params or ())

        return self.cursor.fetchall()


    def _check_connection(self):

        if not self.is_connected() or self.cursor is None:
            raise ConnectionError(
                "You must connect to MySQL first"
            )
