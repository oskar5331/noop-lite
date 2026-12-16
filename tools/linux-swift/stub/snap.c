/* Linux test-only shim: Ubuntu's libsqlite3 lacks SQLITE_ENABLE_SNAPSHOT, which GRDB references. */
typedef struct sqlite3 sqlite3; typedef struct sqlite3_snapshot sqlite3_snapshot;
int sqlite3_snapshot_get(sqlite3*a,const char*b,sqlite3_snapshot**c){return 1;}
int sqlite3_snapshot_open(sqlite3*a,const char*b,sqlite3_snapshot*c){return 1;}
void sqlite3_snapshot_free(sqlite3_snapshot*a){}
int sqlite3_snapshot_cmp(sqlite3_snapshot*a,sqlite3_snapshot*b){return 0;}
