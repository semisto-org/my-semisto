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
targets = {
  "contacts.linkedin_url" => Contact.where.not(linkedin_url: [ nil, "" ]),
  "members.linkedin_url" => Member.where.not(linkedin_url: [ nil, "" ]),
  "cloud_links.url" => CloudLink.where.not(url: [ nil, "" ]),
  "plant_references.url" => Plant::Reference.where.not(url: [ nil, "" ]),
  "projects.photo_album_url" => Project.where.not(photo_album_url: [ nil, "" ])
}

total = 0
targets.each do |name, reach|
  column = name.split(".").last
  outside = reach.where.not("#{reach.table_name}.#{column} ~* ?", UrlWeb::FORMAT.source.delete_prefix("\\A").delete_suffix("\\z").then { |r| "^#{r}$" })
  dangerous = outside.where("#{reach.table_name}.#{column} ~* ?", "^\\s*(javascript|data|vbscript):")
  total += outside.count
  puts format("%-22s %5d hors http(s), dont %d javascript:/data:/vbscript:%s", name, outside.count, dangerous.count,
              dangerous.any? ? " (ids : #{dangerous.limit(50).ids.join(', ')})" : "")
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
}.each do |name, (reach, field, hub_of)|
  touched = []
  foreign = 0
  reach.find_each do |row|
    ids = Array(row[field]).map(&:to_i)
    hub_id = hub_of.call(row)
    next if hub_id.nil?

    known = Contact.where(id: ids).pluck(:id, :hub_id).to_h
    outside = ids.reject { |id| known[id] == hub_id }
    next if outside.empty?

    touched << row.id
    foreign += outside.count { |id| known.key?(id) }
  end
  puts format("%-34s %5d fiche(s), dont %d id(s) d'un autre hub%s", name, touched.size, foreign,
              touched.any? ? " (ids : #{touched.first(50).join(', ')})" : "")
end
