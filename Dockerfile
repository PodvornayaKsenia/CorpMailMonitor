FROM debian:trixie-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends cmake g++ make qt6-base-dev libssl-dev && rm -rf /var/lib/apt/lists/*
WORKDIR /work
COPY CMakeLists.txt demo_mail.json ./
COPY src src
COPY sql sql
RUN cmake -S . -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build -j2 

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends libssl3t64 libqt6widgets6 libqt6sql6-psql qt6-qpa-plugins qt6-translations-l10n fonts-dejavu-core libxcb-cursor0 && rm -rf /var/lib/apt/lists/*
COPY --from=build /work/build/CorpMailMonitor /opt/corpmail/
COPY --from=build /work/build/demo_mail.json /opt/corpmail/
COPY --from=build /work/build/sql /opt/corpmail/sql
ENV PATH="/opt/corpmail:${PATH}"
USER 1000:1000
CMD ["CorpMailMonitor"]
