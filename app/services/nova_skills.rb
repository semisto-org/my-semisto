require "net/http"
require "json"

# Les COMPÉTENCES de Nova, collées à son prompt système par `NovaBrain#respond`.
#
# Deux sources, dans cet ordre : les savoirs écrits DANS TERRANOVA (`NovaSkill`,
# ISC-618) puis les dépôts GitHub configurés en Adminland (`NovaSkillRepo`,
# ISC-34). Les globaux avant ceux du hub, des deux côtés : ce qui vient après
# précise ce qui vient avant.
#
# ── POURQUOI LA BASE EST ARRIVÉE DEVANT ──────────────────────────────────────
# Les membres de Semisto ne sont pas informaticiens : corriger un tarif ou une
# procédure ne peut pas passer par une pull request. Les dépôts restent — rien
# n'est retiré — mais ils ne sont plus le seul chemin.
#
# ── ET POURQUOI IL Y A UN CACHE ──────────────────────────────────────────────
# `load` interrogeait l'API GitHub À CHAQUE MESSAGE, sans cache. Sur un dépôt
# public sans jeton, la limite est de 60 requêtes par heure et par IP : au-delà,
# GitHub répond 403, le `rescue` rendait `""`, et Nova continuait de répondre
# SANS AUCUNE de ses compétences — sans que rien ne le signale. Une dégradation
# silencieuse est pire qu'une panne : personne ne la cherche.
#
# Les deux caches n'ont pas la même nature, et c'est voulu :
#   • la BASE est cachée sur une clé qui contient le `maximum(:updated_at)` des
#     lignes concernées — éditer un savoir le rend visible au message SUIVANT,
#     sans attendre d'expiration. C'est ce qu'on attend d'un écran d'édition ;
#   • les DÉPÔTS sont cachés 10 minutes, en durée. On ne peut pas savoir qu'un
#     dépôt a bougé sans l'interroger, et l'interroger est précisément ce qu'on
#     veut éviter.
class NovaSkills
  RAW_HOST = "https://raw.githubusercontent.com"
  API_HOST = "https://api.github.com"

  # La borne du BLOB entier. Un catalogue qui grossit sans limite finit par
  # coûter plus cher que la conversation qu'il sert, et par pousser le reste du
  # prompt hors de la fenêtre. On tronque à un savoir ENTIER — jamais au milieu
  # d'une phrase — et on le DIT dans le blob : un catalogue amputé en silence
  # ferait chercher longtemps pourquoi Nova ignore la moitié de ce qu'elle sait.
  MAX_BLOB = 60_000
  TRONQUE = "[…] catalogue tronqué"

  REPOS_TTL = 10.minutes

  def self.load(hub)
    morceaux = base_blob(hub) + repos_blob(hub)
    return "" if morceaux.empty?

    corps = assembler(morceaux)
    corps.present? ? "\n\n# Compétences chargées (skills)\n#{corps}" : ""
  rescue
    ""
  end

  # ── La base ────────────────────────────────────────────────────────────────

  def self.base_blob(hub)
    skills = NovaSkill.for_hub(hub)
    empreinte = skills.maximum(:updated_at)&.to_f
    return [] if empreinte.nil?

    Rails.cache.fetch([ "nova_skills", "base", hub&.id, empreinte, skills.count ]) do
      skills.includes(:rich_text_body).map { |s| rendre(s) }.compact
    end
  end

  # `## <titre>`, puis « quand l'utiliser » s'il est renseigné, puis le corps en
  # texte brut. Le format est celui d'un skill de dépôt : les deux sources se
  # lisent pareil, et Nova n'a pas à savoir d'où vient ce qu'elle lit.
  def self.rendre(skill)
    corps = skill.corps
    return nil if corps.blank?

    lignes = [ "## #{skill.title}" ]
    lignes << "_Quand l'utiliser : #{skill.usage}_" if skill.usage.present?
    lignes << corps
    lignes.join("\n")
  end

  # ── Les dépôts ─────────────────────────────────────────────────────────────

  def self.repos_blob(hub)
    repos = NovaSkillRepo.for_hub(hub).to_a
    return [] if repos.empty?

    repos.filter_map do |r|
      Rails.cache.fetch([ "nova_skills", "repo", r.id, r.updated_at.to_f ], expires_in: REPOS_TTL) { skills_for(r) }
    end
  end

  # ── L'assemblage ───────────────────────────────────────────────────────────

  # On ajoute un morceau ENTIER ou pas du tout. Couper au caractère près
  # donnerait un savoir qui s'arrête au milieu d'une phrase — pire qu'un savoir
  # absent, parce qu'on le croirait complet.
  def self.assembler(morceaux)
    retenus = []
    total = 0
    tronque = false

    morceaux.each do |m|
      cout = m.length + (retenus.empty? ? 0 : 2) # le "\n\n" de jonction
      if total + cout > MAX_BLOB
        tronque = true
        next
      end
      retenus << m
      total += cout
    end

    retenus << TRONQUE if tronque
    retenus.join("\n\n")
  end

  # ── GitHub (inchangé, seulement déplacé sous le cache) ─────────────────────

  def self.skills_for(repo)
    owner_repo = repo.repo_url.to_s[%r{github\.com[:/]+([^/]+/[^/.]+)}, 1] or return nil
    files = list_skill_files(owner_repo, repo.access_token)
    return nil if files.blank?
    files.filter_map { |path| fetch_raw(owner_repo, path, repo.access_token) }.join("\n\n").presence
  rescue
    nil
  end

  def self.list_skill_files(owner_repo, token)
    json = http_get("#{API_HOST}/repos/#{owner_repo}/contents/skills", token, accept: "application/vnd.github+json")
    return [] if json.blank?
    JSON.parse(json).select { |f| f["name"].to_s.end_with?(".md") }.map { |f| f["path"] }
  rescue
    []
  end

  def self.fetch_raw(owner_repo, path, token)
    http_get("#{RAW_HOST}/#{owner_repo}/HEAD/#{path}", token)
  end

  def self.http_get(url, token, accept: "text/plain")
    uri = URI(url)
    req = Net::HTTP::Get.new(uri)
    req["Accept"] = accept
    req["Authorization"] = "Bearer #{token}" if token.present?
    req["User-Agent"] = "Terranova-Nova"
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 8) { |h| h.request(req) }
    res.is_a?(Net::HTTPSuccess) ? res.body : nil
  rescue
    nil
  end
end
