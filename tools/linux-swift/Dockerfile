FROM swift:6.1-noble
# Linux-only test image: system sqlite + a stub for the snapshot API Ubuntu builds without.
RUN apt-get update && apt-get install -y libsqlite3-dev && rm -rf /var/lib/apt/lists/*
COPY stub/snap.c /tmp/snap.c
RUN clang -shared -fPIC -o /usr/lib/libsqlsnapstub.so /tmp/snap.c
