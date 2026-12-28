# Arturo is built from source, with arturo/worlds.patch applied,
# so that a program can report its lines, errors and prints.
FROM nimlang/nim:2.4.2@sha256:1ea3d38e4ac7d2ec0ea304c0f8ca923cdcbe3d94953dc93ccac5e3541e28ec73 AS arturo

WORKDIR /build

ADD https://github.com/arturo-lang/arturo/archive/refs/tags/v0.11.0.tar.gz arturo.tar.gz
COPY arturo/worlds.patch .

RUN tar -xzf arturo.tar.gz \
    && cd arturo-0.11.0 \
    && git apply ../worlds.patch \
    && ./build.nims \
    && cp bin/arturo /build/arturo-bin

FROM ubuntu:26.04@sha256:d66b366dac61b575bee2aef07e9c26e8070096fbe84a3d4d3eb0da069b5d76db

WORKDIR /opt/test-runner

COPY --from=arturo /build/arturo-bin /usr/local/bin/arturo

RUN apt-get update \
    # Install required runtime dependencies
    && apt-get install -y --no-install-recommends jq \
    && arturo --package install unitt 4.0.0 \
    && arturo --package install artcism 1.0.0 \
    && chmod +x /root/.arturo/packages/cache/artcism/1.0.0/src/worker.sh \
    # Clean up
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    && rm -rf /usr/share/icons /usr/share/doc /usr/share/man

COPY bin/run.sh bin/run-program.sh bin/
ENTRYPOINT ["/opt/test-runner/bin/run.sh"]
