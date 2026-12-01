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
COMPTE = GMAIL ? "formations@semisto.org" : "google@semisto.org"
VARIABLE = GMAIL ? "GMAIL_ACADEMY_REFRESH_TOKEN" : "GOOGLE_MEET_REFRESH_TOKEN"
AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN_URL = "https://oauth2.googleapis.com/token"

client_id = ARGV[0] || ENV["GOOGLE_MEET_CLIENT_ID"]
client_secret = ARGV[1] || ENV["GOOGLE_MEET_CLIENT_SECRET"]

if client_id.to_s.empty? || client_secret.to_s.empty?
  abort "Usage : ruby script/google_meet_refresh_token.rb <CLIENT_ID> <CLIENT_SECRET> [SCOPES]"
end

serveur = TCPServer.new("127.0.0.1", 0)
port = serveur.addr[1]
redirect_uri = "http://localhost:#{port}"
etat = SecureRandom.hex(16)

autorisation = URI(AUTH_URL)
autorisation.query = URI.encode_www_form(
  client_id: client_id,
  redirect_uri: redirect_uri,
  response_type: "code",
  scope: SCOPE,
  # `offline` + `consent` : sans les deux, Google ne rend PAS de
  # `refresh_token` à la deuxième autorisation du même client.
  access_type: "offline",
  prompt: "consent",
  state: etat
)

puts "\n1. Ouvre cette adresse dans un navigateur CONNECTÉ AVEC #{COMPTE} :\n\n"
puts autorisation
puts "\n2. Autorise, puis reviens ici. J'attends…\n\n"

client = serveur.accept
ligne = client.gets.to_s
chemin = ligne.split(" ")[1].to_s
parametres = URI.decode_www_form(URI(chemin).query.to_s).to_h

reponse_html = "<!doctype html><meta charset=utf-8><p style='font:16px system-ui'>%s</p>"
message = parametres["code"] ? "C'est bon — retourne au terminal." : "Refusé : #{parametres['error']}"
client.print("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n\r\n#{format(reponse_html, message)}")
client.close
serveur.close

abort "Google a refusé : #{parametres['error']}" if parametres["code"].nil?
abort "État inattendu — recommence." unless parametres["state"] == etat

echange = Net::HTTP.post_form(URI(TOKEN_URL),
                              "code" => parametres["code"],
                              "client_id" => client_id,
                              "client_secret" => client_secret,
                              "redirect_uri" => redirect_uri,
                              "grant_type" => "authorization_code")
corps = JSON.parse(echange.body.to_s)
abort "Échange refusé : #{corps['error']} #{corps['error_description']}" if corps["refresh_token"].nil?

puts "\n=== #{VARIABLE} ===\n\n"
puts corps["refresh_token"]
puts "\nColle-le dans Coolify, dans la variable #{VARIABLE} (et NULLE PART AILLEURS), puis redéploie."
puts "⚠️  Ce n'est PAS le jeton de google@ : ne touche pas à GOOGLE_MEET_REFRESH_TOKEN." if GMAIL
puts "Scope obtenu : #{corps['scope']}"

# Le contrôle qui évite de coller un jeton amputé : on RELIT ce que Google a
# accordé et on nomme ce qui manque. Un jeton sans `meetings.space.created`
# casse le bouton « Obtenir un lien Google Meet » — silencieusement, jusqu'au
# prochain clic d'un organisateur.
accordes = corps["scope"].to_s.split(/\s+/)
manquants = SCOPE.split(/\s+/) - accordes
if manquants.any?
  puts "\n⚠️  Scopes DEMANDÉS mais NON accordés : #{manquants.join(' ')}"
  puts "    Ne colle pas ce jeton : refais l'autorisation en cochant tout."
end
