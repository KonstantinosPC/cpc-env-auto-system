import os
from mysql_object import mysql_object
from dotenv import load_dotenv

mysql = None

load_dotenv()

def retrieve(number):
    global mysql

    if number is None:
        exit(0)

    info = mysql.search(
        "machine",
        f"desk={number}"
    )

    if info is None:
        exit(0)
    


def main():
    global mysql

    mysql = mysql_object(
        ip_address=os.getenv("mysql_address"),
        port=os.getenv("mysql_port"),
        user=os.getenv("mysql_user"),
        passwd=os.getenv("mysql_passwd")
    )

    if(
        not mysql.connect(os.getenv("retrieve_db"))
        ):
        print("Error. Couldn't connect to the DB. Check your credentials")
        exit(0)
    else:
        mysql.select_database(os.getenv("retrieve_db"))





    