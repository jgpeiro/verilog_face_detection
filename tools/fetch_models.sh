#!/bin/sh
# Downloads the two open-source models used to build src/face_rom.v
set -e
cd "$(dirname "$0")/.." && mkdir -p models && cd models
curl -sSL -o lbpcascade_frontalface.xml \
  https://raw.githubusercontent.com/opencv/opencv/4.x/data/lbpcascades/lbpcascade_frontalface.xml
curl -sSL -o shape_predictor_68_face_landmarks.dat.bz2 \
  https://raw.githubusercontent.com/davisking/dlib-models/master/shape_predictor_68_face_landmarks.dat.bz2
bunzip2 -f shape_predictor_68_face_landmarks.dat.bz2
ls -la
