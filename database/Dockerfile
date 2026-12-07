FROM mongo:7

LABEL description="UVMS Custom MongoDB Database"

ENV MONGO_INITDB_DATABASE=uvms

COPY init.js /docker-entrypoint-initdb.d/01-init.js

EXPOSE 27017
