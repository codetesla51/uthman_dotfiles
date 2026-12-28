#!/bin/bash

if systemctl --user is-active --quiet hypridle.service; then
  echo '{"text": ""}'
else
  echo '{"text": "󱫖", "tooltip": "Idle lock disabled", "class": "active"}'
fi
