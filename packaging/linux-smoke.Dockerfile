ARG BASE=ubuntu:22.04
FROM ${BASE}
# Virtual display and software GPU stand in for the user's desktop and display driver.
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    xvfb xauth libegl1 libegl-mesa0 libgl1 libgl1-mesa-dri dbus-x11 && \
    rm -rf /var/lib/apt/lists/*
COPY dist/*.deb /tmp/archive.deb
CMD ["sh", "-ec", "dpkg -i /tmp/archive.deb && useradd -m reader && su - reader -c 'timeout 60 xvfb-run -a env LIBGL_ALWAYS_SOFTWARE=1 LIBGL_DEBUG=verbose RECORD_EVERYTHING_SMOKE=1 record-everything'"]
