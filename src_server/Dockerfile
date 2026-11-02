FROM alpine:3.22 AS build
RUN apk add --no-cache \
  build-base \
  boost-dev \
  cmake \
  fmt-dev \
  luajit-dev \
  mariadb-connector-c-dev \
  openssl-dev \
  pugixml-dev \
  samurai

COPY src_server/cmake /usr/src/forgottenserver/cmake/
COPY src_server/src /usr/src/forgottenserver/src/
COPY src_server/CMakeLists.txt src_server/CMakePresets.json /usr/src/forgottenserver/
WORKDIR /usr/src/forgottenserver
RUN cmake --preset default -DUSE_LUAJIT=ON && cmake --build --config RelWithDebInfo --preset default

FROM alpine:3.22
RUN apk add --no-cache \
  boost-iostreams \
  boost-locale \
  boost-system \
  boost-json \
  fmt \
  luajit \
  mariadb-connector-c \
  openssl \
  pugixml

COPY --from=build /usr/src/forgottenserver/build/RelWithDebInfo/tfs /game/tfs
COPY src_server/data /srv/data/
COPY LICENSE README.md src_server/*.dist src_server/*.sql src_server/key.pem /srv/

EXPOSE 7171 7172
WORKDIR /srv
VOLUME /srv
ENTRYPOINT ["/game/tfs"]
