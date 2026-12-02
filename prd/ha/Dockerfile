FROM pgvector/pgvector@sha256:b513c48566e4777cd3370451400000c78eda6a08131d68f4c31d4a76f27bd8fd AS vector
FROM postgres@sha256:87c8b42f423b45d5247e6aa8fdb2e7762fec164c68a50fe3eb07e7bfcaf4dbcf
COPY --from=vector /usr/lib/postgresql/17/lib/vector.so /usr/lib/postgresql/17/lib/vector.so
COPY --from=vector /usr/share/postgresql/17/extension/vector* /usr/share/postgresql/17/extension/
COPY packages/*.deb /tmp/ha-packages/
RUN dpkg -i /tmp/ha-packages/*.deb && rm -rf /tmp/ha-packages \
    && pg_autoctl version
ENV PGDATA=/state/pgdata XDG_CONFIG_HOME=/state/keeper-config XDG_DATA_HOME=/state/keeper-data PGPASSFILE=/state/ha.pgpass
COPY keeper.sh /usr/local/bin/wlp-ha
RUN chmod 0755 /usr/local/bin/wlp-ha
ENTRYPOINT ["/usr/local/bin/wlp-ha"]
