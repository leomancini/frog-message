#!/bin/zsh
# builds the helper that reads and presses whatsapp's controls
cd "${0:A:h}" && swiftc -O src/whatsapp-ax.swift -o whatsapp-ax
