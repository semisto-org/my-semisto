# Durcissement (UrlWeb) : LISTE les adresses déjà en base qui ne sont pas
# http(s) et que l'écran n'affiche donc plus en lien. Lecture seule : ne
# modifie rien, n'imprime ni l'adresse ni la personne (ids et compte seulement).
#
#   bin/rails runner script/verifier_urls_web.rb
#
# Une adresse sans schéma (« www.linkedin.com/in/… ») est récupérable : la
# ré-enregistrer depuis la fiche la normalise en https://. Une adresse en
# `javascript:` ou `data:` est à vider à la main, après examen.
cibles = {
  "contacts.linkedin_url" => Contact.where.not(linkedin_url: [ nil, "" ]),
  "members.linkedin_url" => Member.where.not(linkedin_url: [ nil, "" ]),
  "cloud_links.url" => CloudLink.where.not(url: [ nil, "" ]),
  "plant_references.url" => Plant::Reference.where.not(url: [ nil, "" ]),
  "projects.photo_album_url" => Project.where.not(photo_album_url: [ nil, "" ])
}

total = 0
cibles.each do |nom, portee|
  colonne = nom.split(".").last
  hors = portee.where.not("#{portee.table_name}.#{colonne} ~* ?", UrlWeb::FORMAT.source.delete_prefix("\\A").delete_suffix("\\z").then { |r| "^#{r}$" })
  dangereux = hors.where("#{portee.table_name}.#{colonne} ~* ?", "^\\s*(javascript|data|vbscript):")
  total += hors.count
  puts format("%-22s %5d hors http(s), dont %d javascript:/data:/vbscript:%s", nom, hors.count, dangereux.count,
              dangereux.any? ? " (ids : #{dangereux.limit(50).ids.join(', ')})" : "")
end
puts total.zero? ? "RAS : toutes les adresses sont http(s)." : "#{total} adresse(s) à revoir."
