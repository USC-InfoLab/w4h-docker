FROM postgres:18 AS fft-build
RUN apt-get update && apt-get install -y --no-install-recommends build-essential postgresql-server-dev-18
COPY --from=fft Makefile fft_approximate.control /src/
COPY --from=fft src/*.c src/*.h /src/src/
COPY --from=fft sql /src/sql
WORKDIR /src
RUN sed -i 's/\r$//' Makefile && make PG_CONFIG=/usr/lib/postgresql/18/bin/pg_config install

FROM postgres:18
COPY --from=fft-build /usr/lib/postgresql/18/lib/fft_approximate.so /usr/lib/postgresql/18/lib/
COPY --from=fft-build /usr/share/postgresql/18/extension/fft_approximate* /usr/share/postgresql/18/extension/
COPY db/init.sql /docker-entrypoint-initdb.d/10-w4h.sql
COPY setup/w4h-setup backup/w4h-backup /usr/local/bin/
# A Windows checkout may have CRLF line ends, which break the scripts.
RUN sed -i 's/\r$//' /usr/local/bin/w4h-setup /usr/local/bin/w4h-backup && chmod 755 /usr/local/bin/w4h-*
ARG W4H_RELEASE=local
RUN echo "$W4H_RELEASE" > /etc/w4h-release
