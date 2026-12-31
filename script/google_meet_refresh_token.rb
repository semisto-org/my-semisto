#!/usr/bin/env ruby
# frozen_string_literal: true

# T9 Réunions (ISC-821, #997) — OBTENIR LE JETON DE RAFRAÎCHISSEMENT GOOGLE.
#
# À lancer UNE FOIS, sur le poste de Michael, connecté au navigateur avec le
# compte `google@semisto.org`. Il rend un `refresh_token` à coller dans Coolify
# (`GOOGLE_MEET_REFRESH_TOKEN`). Marche à suivre complète : `Plans/GoogleMeet.md`.
#
#   ruby script/google_meet_refresh_token.rb <CLIENT_ID> <CLIENT_SECRET>
#
# Pas de gem, pas de Rails : Ruby nu, stdlib seule — pour que ce script marche
# sur n'importe quel poste, y compris hors du dépôt.
#
# Pourquoi un petit serveur local plutôt qu'un copier-coller de code : Google a
# fermé le flux « hors navigateur » (`urn:ietf:wg:oauth:2.0:oob`) en 2022. Un
# identifiant client de type « Application de bureau » n'accepte plus qu'une
# redirection en boucle locale (`http://localhost:<port>`) — d'où les vingt
# lignes de `TCPServer` ci-dessous, qui n'attendent qu'UNE requête et s'arrêtent.

require "json"
require "net/http"
require "securerandom"
require "socket"
require "uri"

# Le scope demandé. Par défaut, celui de Meet SEUL — cette application crée des
# espaces Meet et rien d'autre. On peut en demander PLUSIEURS, séparés par une
# espace, via un 3e argument ou GOOGLE_OAUTH_SCOPE : c'est la seule façon
# d'obtenir un jeton qui porte plusieurs droits, car Google REMPLACE le jeton
# à chaque autorisation au lieu d'y ajouter — redemander Calendar seul ferait
# perdre Meet. Voir Plans/GoogleMeet.md, § « Ajouter un droit au jeton ».
SCOPE_MEET = "https://www.googleapis.com/auth/meetings.space.created".freeze
SCOPE_CALENDAR = "https://www.googleapis.com/auth/calendar.events".freeze
SCOPE = ARGV[2] || ENV["GOOGLE_OAUTH_SCOPE"] || SCOPE_MEET
# Le jeton Gmail d'Academy (Plans/GmailAcademy.md) est celui d'un AUTRE compte
# (formations@) et va dans une AUTRE variable. Le 2026-10-24, la sortie
# annonçait GOOGLE_MEET_REFRESH_TOKEN dans tous les cas : le jeton Gmail y a
# été collé et a remplacé celui de google@ (Meet, Agenda, Drive).
SCOPE_GMAIL_SEND = "https://www.googleapis.com/auth/gmail.send".freeze
GMAIL = SCOPE.split(/\s+/).include?(SCOPE_GMAIL_SEND)
ACCOUNT = GMAIL ? "formations@semisto.org" : "google@semisto.org"
VARIABLE = GMAIL ? "GMAIL_ACADEMY_REFRESH_TOKEN" : "GOOGLE_MEET_REFRESH_TOKEN"
AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN_URL = "https://oauth2.googleapis.com/token"

client_id = ARGV[0] || ENV["GOOGLE_MEET_CLIENT_ID"]
client_secret = ARGV[1] || ENV["GOOGLE_MEET_CLIENT_SECRET"]

if client_id.to_s.empty? || client_secret.to_s.empty?
  abort "Usage : ruby script/google_meet_refresh_token.rb <CLIENT_ID> <CLIENT_SECRET> [SCOPES]"
end

server = TCPServer.new("127.0.0.1", 0)
port = server.addr[1]
redirect_uri = "http://localhost:#{port}"
state = SecureRandom.hex(16)

permission = URI(AUTH_URL)
permission.query = URI.encode_www_form(
  client_id: client_id,
  redirect_uri: redirect_uri,
  response_type: "code",
  scope: SCOPE,
  # `offline` + `consent` : sans les deux, Google ne rend PAS de
  # `refresh_token` à la deuxième autorisation du même client.
  access_type: "offline",
  prompt: "consent",
  state: state
)

puts "\n1. Ouvre cette adresse dans un navigateur CONNECTÉ AVEC #{ACCOUNT} :\n\n"
puts permission
puts "\n2. Autorise, puis reviens ici. J'attends…\n\n"

client = server.accept
row = client.gets.to_s
path = row.split(" ")[1].to_s
parameters = URI.decode_www_form(URI(path).query.to_s).to_h

answer_html = "<!doctype html><meta charset=utf-8><p style='font:16px system-ui'>%s</p>"
message = parameters["code"] ? "C'est bon — retourne au terminal." : "Refusé : #{parameters['error']}"
client.print("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n\r\n#{format(answer_html, message)}")
client.close
server.close

abort "Google a refusé : #{parameters['error']}" if parameters["code"].nil?
abort "État inattendu — recommence." unless parameters["state"] == state

exchange = Net::HTTP.post_form(URI(TOKEN_URL),
                              "code" => parameters["code"],
                              "client_id" => client_id,
                              "client_secret" => client_secret,
                              "redirect_uri" => redirect_uri,
                              "grant_type" => "authorization_code")
body = JSON.parse(exchange.body.to_s)
abort "Échange refusé : #{body['error']} #{body['error_description']}" if body["refresh_token"].nil?

puts "\n=== #{VARIABLE} ===\n\n"
puts body["refresh_token"]
puts "\nColle-le dans Coolify, dans la variable #{VARIABLE} (et NULLE PART AILLEURS), puis redéploie."
puts "⚠️  Ce n'est PAS le jeton de google@ : ne touche pas à GOOGLE_MEET_REFRESH_TOKEN." if GMAIL
puts "Scope obtenu : #{body['scope']}"

# Le contrôle qui évite de coller un jeton amputé : on RELIT ce que Google a
# accordé et on nomme ce qui manque. Un jeton sans `meetings.space.created`
# casse le bouton « Obtenir un lien Google Meet » — silencieusement, jusqu'au
# prochain clic d'un organisateur.
granted = body["scope"].to_s.split(/\s+/)
missing = SCOPE.split(/\s+/) - granted
if missing.any?
  puts "\n⚠️  Scopes DEMANDÉS mais NON accordés : #{missing.join(' ')}"
  puts "    Ne colle pas ce jeton : refais l'autorisation en cochant tout."
end
