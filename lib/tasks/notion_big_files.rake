# Rapatrie les fichiers Notion que l'API publique ne peut pas recevoir.
#
# Pourquoi cette tâche existe : Cloudflare plafonne un corps de requête à 100 Mo
# et rend un `413` depuis l'edge, sans que Rails en sache rien. Or les designs
# portent des relevés LiDAR, des vidéos d'explication et des esquisses qui pèsent
# jusqu'à 1 Go. Ces fichiers ne peuvent donc franchir NI l'API publique, NI
# l'interface web — qui passe par le même edge. Le seul chemin est celui-ci :
# depuis le conteneur, qui a Internet en sortie et parle à Postgres et au stockage
# sans traverser Cloudflare.
#
# Le manifeste est produit par la vague de reprise (`reprendre.ts`), qui consigne
# chaque échec avec l'identifiant du bloc Notion d'origine. On ne conserve PAS
# l'URL : une URL signée Notion expire, et un manifeste vieux d'une heure ne vaut
# plus rien. On redemande donc une URL fraîche bloc par bloc au moment du transfert.
#
#   MANIFEST=/rails/tmp/gros-fichiers.json NOTION_TOKEN=ntn_… bin/rails legacy:notion_big_files
#
# Format du manifeste : [{"project_id": 19, "title": "20_02_2025.ply", "block_id": "…"}]

namespace :legacy do
  desc "Rapatrie les fichiers Notion trop lourds pour Cloudflare (>100 Mo) — nécessite MANIFEST et NOTION_TOKEN."
  task notion_big_files: :environment do
    require "net/http"
    require "json"

    token = ENV["NOTION_TOKEN"].presence or abort("[notion_big_files] NOTION_TOKEN manquant")
    path  = ENV["MANIFEST"].presence or abort("[notion_big_files] MANIFEST manquant (chemin du JSON)")
    entries = JSON.parse(File.read(path))
    dry = ENV["DRY"].present?

    nova = User.nova
    done = 0
    skipped = 0
    failed = []

    entries.each do |e|
      project = Project.find_by(id: e["project_id"])
      unless project
        failed << "#{e['title']} — projet #{e['project_id']} introuvable"
        next
      end

      # Idempotence : même clé que la vague côté API — le titre dans le projet.
      if project.recordings.where(recordable_type: "Upload", title: e["title"]).exists?
        skipped += 1
        next
      end

      vault = project.recordings.find_by(recordable_type: "Vault")
      unless vault
        failed << "#{e['title']} — pas de coffre sur le projet #{project.id}"
        next
      end

      begin
        url = fresh_file_url(token, e["block_id"])
        raise "aucune URL de fichier sur le bloc #{e['block_id']}" if url.blank?

        if dry
          puts "  [à blanc] #{e['title']} — URL fraîche obtenue"
          done += 1
          next
        end

        Tempfile.create([ "notion", File.extname(e["title"]).presence || ".bin" ]) do |tmp|
          tmp.binmode
          bytes = stream_to(url, tmp)
          tmp.rewind

          upload = Upload.new
          upload.file.attach(io: tmp, filename: e["title"])
          Recording.compose!(
            bucket: project, creator: nova, parent: vault,
            recordable: upload, title: e["title"]
          )
          puts "  ✓ #{e['title']} — #{(bytes / 1_048_576.0).round(1)} Mo → projet #{project.id}"
          done += 1
        end
      rescue StandardError => err
        failed << "#{e['title']} — #{err.class}: #{err.message}"
      end
    end

    puts "\n#{done} rapatriés · #{skipped} déjà là · #{failed.size} en échec"
    failed.each { |f| puts "  ⚠️  #{f}" }
    abort("[notion_big_files] #{failed.size} échec(s)") if failed.any?
  end
end

# Redemande à Notion l'URL signée d'un bloc fichier. Les signatures expirent :
# c'est la raison pour laquelle le manifeste porte un identifiant de bloc et
# jamais une URL.
def fresh_file_url(token, block_id)
  uri = URI.parse("https://api.notion.com/v1/blocks/#{block_id}")
  req = Net::HTTP::Get.new(uri)
  req["Authorization"] = "Bearer #{token}"
  req["Notion-Version"] = "2022-06-28"
  res = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) { |http| http.request(req) }
  raise "Notion #{res.code} sur le bloc #{block_id}" unless res.is_a?(Net::HTTPSuccess)

  block = JSON.parse(res.body)
  payload = block[block["type"]] || {}
  payload.dig("file", "url") || payload.dig("external", "url")
end

# Ruisselle le corps vers un fichier plutôt que de le charger en mémoire :
# `Legacy::NotionClient#download` lit tout d'un coup, ce qui convient à une image
# et pas à un relevé LiDAR d'un gigaoctet.
def stream_to(url, io)
  bytes = 0
  uri = URI.parse(url)
  Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https") do |http|
    http.request(Net::HTTP::Get.new(uri)) do |res|
      raise "téléchargement #{res.code}" unless res.is_a?(Net::HTTPSuccess)

      res.read_body do |chunk|
        io.write(chunk)
        bytes += chunk.bytesize
      end
    end
  end
  bytes
end
