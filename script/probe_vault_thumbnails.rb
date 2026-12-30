# #873 — pourquoi aucune vignette dans le coffre des Griants ?
#
# Lecture SEULE. On mesure les trois conditions de `nil` de
# `VaultsHelper#vault_thumbnail_representation` sur les blobs RÉELS, plutôt que
# de déduire laquelle s'applique. L'écart de gravité entre « mauvais
# content_type » (réparable) et « octets absents du stockage » (reprise Notion
# non terminée) justifie de mesurer.
VAULT_ID = Integer(ENV.fetch("VAULT_ID", "5380"))

root = Recording.find_by(id: VAULT_ID)
abort "Recording #{VAULT_ID} introuvable" if root.nil?
puts "COFFRE: ##{root.id} #{root.title.inspect} (#{root.recordable_type}) — projet #{root.bucket&.name.inspect}"

# Tous les Uploads sous ce coffre, dossiers compris.
ids = [ root.id ]
level = [ root.id ]
until level.empty?
  level = Recording.where(parent_id: level).pluck(:id)
  ids.concat(level)
end
uploads = Recording.where(parent_id: ids, recordable_type: "Upload").includes(:recordable)
puts "UPLOADS: #{uploads.size}"

account = Hash.new(0)
examples = Hash.new { |h, k| h[k] = [] }

uploads.each do |r|
  up = r.recordable
  f = up&.file
  unless f&.attached?
    account[:sans_piece_jointe] += 1
    examples[:sans_piece_jointe] << r.title
    next
  end
  blob = f.blob
  present = begin
    blob.service.exist?(blob.key)
  rescue StandardError => e
    "ERREUR:#{e.class}"
  end
  key = [
    blob.content_type,
    f.representable? ? "representable" : "NON-representable",
    present == true ? "octets-presents" : "OCTETS-ABSENTS(#{present})"
  ].join(" | ")
  account[key] += 1
  examples[key] << "#{r.title} (#{blob.filename})" if examples[key].size < 3
end

puts "\n=== RÉPARTITION ==="
account.sort_by { |_, n| -n }.each do |key, n|
  puts format("%4d  %s", n, key)
  examples[key].each { |e| puts "        ex. #{e}" }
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
