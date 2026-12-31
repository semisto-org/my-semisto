# 2026-11-04 — L'ÉCUSSON D'UNE MISSION (Food Forest Heroes, étape 7) : une
# illustration ronde, façon écusson brodé, générée par Magnific d'après le
# titre et le chantier de la mission. Les Heroes collectionnent les écussons
# des missions qu'ils ont vécues (« Mon parcours »), et on les remet en vrai au
# Welcome Day suivant.
#
# Le parcours : `start!` demande l'image (statut `pending`), puis `MissionCrestJob`
# relit la tâche toutes les 10 secondes ; terminée, l'image est attachée.
# Échec ou délai dépassé (30 essais) : statut `failed`, l'admin peut relancer.
class MissionCrest
  MAX_ATTEMPTS = 30

  CATEGORY_PATTERNS = {
    "communication" => "a speaking trumpet flower and a small bird",
    "experience" => "a group of visitors walking under fruit trees",
    "implementation" => "a spade planting a young fruit tree",
    "academy_logistics" => "an open notebook with seedlings",
    "kids" => "a child's hand holding a seedling",
    "nursery_school" => "rows of potted seedlings in a nursery",
    "plant_database" => "a botanical leaf with fine labels",
    "conferences" => "a circle of chairs under a large tree",
    "transversal" => "intertwined roots forming a circle"
  }.freeze

  def self.prompt_for(mission)
    reason = CATEGORY_PATTERNS[mission.category] || "a young edible forest with layered trees"
    "Round embroidered patch badge, flat illustration, for a volunteer mission called \"#{mission.title}\" " \
      "in a food forest association. Central motif: #{reason}. Warm natural palette of forest green, plum and soft cream, " \
      "stitched border, simple shapes, no text, no letters, centered on a plain off-white background."
  end

  def initialize(mission, client: Magnific::Client.new)
    @mission = mission
    @client = client
  end

  def start!
    task_id = @client.start(self.class.prompt_for(@mission))
    @mission.update_columns(crest_status: "pending", crest_task_id: task_id, crest_attempts: 0, crest_error: nil)
    MissionCrestJob.set(wait: 10.seconds).perform_later(@mission)
    true
  rescue Magnific::Error => e
    fail!(e.message)
    false
  end

  # Une relecture de la tâche : vrai quand c'est fini (réussi ou non).
  def poll!
    return true unless @mission.crest_status == "pending" && @mission.crest_task_id
    status, urls = @client.status(@mission.crest_task_id)
    case status
    when "COMPLETED"
      url = urls.first or return fail!("Magnific : aucune image rendue")
      @mission.crest.attach(io: StringIO.new(@client.download(url)), filename: "ecusson-mission-#{@mission.id}.png", content_type: "image/png")
      @mission.update_columns(crest_status: nil, crest_task_id: nil, crest_error: nil)
      true
    when "FAILED"
      fail!("Magnific : génération échouée")
    else
      @mission.increment!(:crest_attempts)
      @mission.crest_attempts >= MAX_ATTEMPTS ? fail!("Magnific : délai dépassé") : false
    end
  rescue Magnific::Error => e
    fail!(e.message)
  end

  private

  def fail!(message)
    @mission.update_columns(crest_status: "failed", crest_error: message.to_s.first(500))
    true
  end
end
