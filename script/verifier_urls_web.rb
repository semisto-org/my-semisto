# Durcissement (UrlWeb) : LISTE les adresses déjà en base qui ne sont pas
# http(s) et que l'écran n'affiche donc plus en lien. Lecture seule : ne
# modifie rien, n'imprime ni l'adresse ni la personne (ids et compte seulement).
#
#   bin/rails runner script/verifier_urls_web.rb
#
# Une adresse sans schéma (« www.linkedin.com/in/… ») est récupérable, mais
# pas en ré-enregistrant la fiche telle quelle : une valeur ancienne renvoyée
# inchangée n'est ni normalisée ni contrôlée (`UrlWeb`, pour ne pas bloquer le
# reste de la fiche). Il faut la retaper ou la corriger dans le champ : une
# saisie neuve sans schéma reçoit alors https://. `plant_references.url` n'a
# pas ce contrôle au modèle (seul l'écran le protège) : à corriger à la main.
# Une adresse en `javascript:` ou `data:` est à vider à la main, après examen.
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

# Les ids de contacts qui ne désignent plus un contact DU HUB (contact supprimé,
# fusionné, ou d'un autre hub) : l'écran ne les montre plus et ne les recopie
# plus, mais ils restent en base. Lecture seule, ids des fiches seulement.
puts
puts "Ids de contacts hors du hub (disparus ou étrangers) :"
{
  "projects.facilitator_ids" => [ Project.where("jsonb_array_length(facilitator_ids) > 0"), :facilitator_ids, ->(p) { p.hub_id } ],
  "projects.access_contact_ids" => [ Project.where("jsonb_array_length(access_contact_ids) > 0"), :access_contact_ids, ->(p) { p.hub_id } ],
  "training_types.trainer_ids" => [ TrainingType.where("jsonb_array_length(trainer_ids) > 0"), :trainer_ids, ->(t) { t.hub_id } ],
  "schedule_entries.facilitator_ids" => [ ScheduleEntry.where("jsonb_array_length(facilitator_ids) > 0"), :facilitator_ids,
                                          ->(e) { Recording.where(recordable_type: "ScheduleEntry", recordable_id: e.id, bucket_type: "Project").joins("INNER JOIN projects ON projects.id = recordings.bucket_id").pick("projects.hub_id") } ]
}.each do |nom, (portee, champ, hub_de)|
  touchees = []
  etrangers = 0
  portee.find_each do |ligne|
    ids = Array(ligne[champ]).map(&:to_i)
    hub_id = hub_de.call(ligne)
    next if hub_id.nil?

    connus = Contact.where(id: ids).pluck(:id, :hub_id).to_h
    hors = ids.reject { |id| connus[id] == hub_id }
    next if hors.empty?

    touchees << ligne.id
    etrangers += hors.count { |id| connus.key?(id) }
  end
  puts format("%-34s %5d fiche(s), dont %d id(s) d'un autre hub%s", nom, touchees.size, etrangers,
              touchees.any? ? " (ids : #{touchees.first(50).join(', ')})" : "")
end
