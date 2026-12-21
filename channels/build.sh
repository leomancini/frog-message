#!/bin/zsh
# builds the helpers that read and press controls in whatsapp and messages
cd "${0:A:h}" && swiftc -O src/whatsapp-ax.swift -o whatsapp-ax && swiftc -O src/imessage-ax.swift -o imessage-ax && echo built
