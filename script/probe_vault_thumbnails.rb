# #873 — pourquoi aucune vignette dans le coffre des Griants ?
#
# Lecture SEULE. On mesure les trois conditions de `nil` de
# `VaultsHelper#vault_thumbnail_representation` sur les blobs RÉELS, plutôt que
# de déduire laquelle s'applique. L'écart de gravité entre « mauvais
# content_type » (réparable) et « octets absents du stockage » (reprise Notion
# non terminée) justifie de mesurer.
VAULT_ID = Integer(ENV.fetch("VAULT_ID", "5380"))

racine = Recording.find_by(id: VAULT_ID)
abort "Recording #{VAULT_ID} introuvable" if racine.nil?
puts "COFFRE: ##{racine.id} #{racine.title.inspect} (#{racine.recordable_type}) — projet #{racine.bucket&.name.inspect}"

# Tous les Uploads sous ce coffre, dossiers compris.
ids = [ racine.id ]
niveau = [ racine.id ]
until niveau.empty?
  niveau = Recording.where(parent_id: niveau).pluck(:id)
  ids.concat(niveau)
end
uploads = Recording.where(parent_id: ids, recordable_type: "Upload").includes(:recordable)
puts "UPLOADS: #{uploads.size}"

compte = Hash.new(0)
exemples = Hash.new { |h, k| h[k] = [] }

uploads.each do |r|
  up = r.recordable
  f = up&.file
  unless f&.attached?
    compte[:sans_piece_jointe] += 1
    exemples[:sans_piece_jointe] << r.title
    next
  end
  blob = f.blob
  present = begin
    blob.service.exist?(blob.key)
  rescue StandardError => e
    "ERREUR:#{e.class}"
  end
  cle = [
    blob.content_type,
    f.representable? ? "representable" : "NON-representable",
    present == true ? "octets-presents" : "OCTETS-ABSENTS(#{present})"
  ].join(" | ")
  compte[cle] += 1
  exemples[cle] << "#{r.title} (#{blob.filename})" if exemples[cle].size < 3
end

puts "\n=== RÉPARTITION ==="
compte.sort_by { |_, n| -n }.each do |cle, n|
  puts format("%4d  %s", n, cle)
  exemples[cle].each { |e| puts "        ex. #{e}" }
end

puts "\n=== TÉMOIN : un avatar, qui LUI s'affiche ==="
av = ActiveStorage::Attachment.where(name: "avatar").last
if av
  b = av.blob
  puts "avatar blob #{b.key} content_type=#{b.content_type} exist?=#{(b.service.exist?(b.key) rescue $!.class)}"
else
  puts "aucun avatar attaché"
end

puts "\n=== SERVICE ==="
puts "service = #{ActiveStorage::Blob.service.class}"
puts "root    = #{ActiveStorage::Blob.service.try(:root).inspect}"
