fx_version 'cerulean'
game 'rdr3'

author 'Arachnid'
description 'Arachnid Medic, Inventory, and Shopkeeper for VORP RedM'
version '1.4.0'

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/app.js',
    'html/images/items/*.png',
    'html/images/weapons/*.png'
}

shared_script 'config.lua'

client_script 'client/main.lua'

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua'
}

dependencies {
    'vorp_core',
    'vorp_inventory',
    'oxmysql'
}

