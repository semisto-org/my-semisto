# ISC-1176/1177 (#1186) — LE MOT DE LIVRAISON, ET LES CAPTURES QUI VONT AVEC.
#
# Le dernier mètre de la boucle, et celui qui décide si tout le reste a servi à
# quelque chose. La personne qui a signalé « le calendrier saute une semaine sur
# mon téléphone » ne veut pas lire « PR #1247 fusionnée » : elle veut savoir ce
# qui change pour elle, où le voir, et qu'on lui demande si c'est réglé.
#
# ── LES CAPTURES, ET POURQUOI ON LES TÉLÉCHARGE ──────────────────────────────
# Michael, 2026-09-09 : « Quand c'est livré, partager un ou plusieurs
# screenshots (si c'est UI) serait très utile. » Les captures existent déjà :
# `pr-screenshot.sh` les publie sur la branche `agent-screenshots` et met des
# liens dans le corps de la PR. Mais LE DÉPÔT EST PRIVÉ — ces liens ne
# s'affichent pas à quelqu'un qui n'a pas de compte GitHub, et la plupart des
# membres de Semisto n'en ont pas. On les RAPATRIE donc en pièces jointes
# ActiveStorage, et aucun lien GitHub n'apparaît dans le mot de livraison.
class BuilderDeliveryJob < BuilderGithubJob
  # ISC-1177 — six captures, cinq mégaoctets chacune. Six parce qu'au-delà le
  # mot de livraison devient une galerie et la phrase se perd ; cinq mégaoctets
  # parce qu'une capture d'écran qui pèse plus que ça n'est pas une capture
  # d'écran, c'est un incident.
  MAX_CAPTURES = 6
  MAX_OCTETS = 5.megabytes
  EXTENSIONS = %w[png jpg jpeg webp].freeze
  BRANCHE_CAPTURES = "agent-screenshots".freeze

  TYPES = { "png" => "image/png", "jpg" => "image/jpeg", "jpeg" => "image/jpeg",
            "webp" => "image/webp" }.freeze

  # Les deux formes émises par `pr-screenshot.sh` (`raw/` sur un dépôt public,
  # `blob/` sur un dépôt privé — c'est la nôtre), plus la forme
  # `raw.githubusercontent.com` qu'un humain colle parfois à la main. Toutes
  # mènent au MÊME chemin dans la branche : c'est lui qu'on capture.
  #
  # UNE SEULE expression, avec une alternance, et non trois passes : trois
  # passes auraient rendu tous les liens `raw` avant tous les liens `blob`,
  # c'est-à-dire l'ordre des REGEX et non celui du document. Or l'ordre des
  # captures dans la PR est celui dans lequel l'agent les a prises — desktop
  # puis mobile —, et c'est le seul qui raconte quelque chose.
  LIEN = %r{
    https://(?:
      github\.com/[\w.-]+/[\w.-]+/(?:raw|blob)
      |raw\.githubusercontent\.com/[\w.-]+/[\w.-]+
    )/#{BRANCHE_CAPTURES}/([^\s)"'<>]+)
  }x

  MAX_MOTS = 150

  def perform(builder_request_id, pr_number)
    demande = BuilderRequest.find_by(id: builder_request_id) or return
    return if demande.recording.nil? || demande.delivered?

    avec_garde(demande, :delivery) { livrer(demande, pr_number) }
  end

  private

  def livrer(demande, pr_number)
    pr = github.pull(pr_number)
    return if pr.nil?

    texte = mot_de_livraison(demande, pr)
    captures = rapatrier(pr[:body])
    # Le graphe exige `planned → in_progress → delivered`. Une PR fusionnée sur
    # une demande restée « Planifié » (l'agent a travaillé sans poser
    # d'étiquette) doit franchir les deux pas, sinon la livraison échouerait sur
    # une transition interdite — et la personne n'apprendrait jamais rien.
    if demande.status == "planned"
      demande.transition!(to: "in_progress", by: User.nova, note: I18n.t("builder.github.in_progress_note"))
    end
    demande.update_column(:github_pr_number, pr[:number])
    demande.transition!(to: "delivered", by: User.nova, note: texte,
                        note_html: corps_html(texte, captures))
    annoncer_sur_github(demande)
  end

  # ── LE TEXTE ────────────────────────────────────────────────────────────────

  def mot_de_livraison(demande, pr)
    texte = ecrire(demande, pr)
    return NovaBuilderVoice::LIVRAISON_FALLBACK if echec?(texte)

    relire(texte, demande, pr)
  end

  # Le lexique interdit s'applique ICI comme au triage (B5) : une régénération en
  # citant les mots fautifs, puis le repli. Un mot de livraison truffé de
  # « déploiement » et de « migration » raterait exactement la personne à qui il
  # s'adresse.
  def relire(texte, demande, pr)
    fautes = NovaBuilderVoice.offenders(texte)
    return texte if fautes.empty?

    Rails.logger.warn("[Builder/delivery] demande ##{demande.id} — jargon (#{fautes.join(", ")}), on régénère")
    second = ecrire(demande, pr, fautes: fautes)
    return second if second.present? && !echec?(second) && NovaBuilderVoice.clean?(second)

    demande.note_interne!(I18n.t("builder.nova.fallback_note"))
    NovaBuilderVoice::LIVRAISON_FALLBACK
  end

  def ecrire(demande, pr, fautes: nil)
    NovaBrain.respond(prompt: prompt(demande, pr, fautes), context: "",
                      hub: Hub.product!, project: Project.builder, actor: User.nova,
                      extra_system: NovaBuilderVoice.prompt,
                      model: :drafting, effort: "medium", task: "delivery")
  end

  def echec?(texte)
    texte.blank? || BuilderIssueDrafter.echecs.include?(texte.to_s.strip)
  end

  def prompt(demande, pr, fautes)
    lignes = []
    lignes << <<~TXT.strip
      On vient de livrer ce que cette personne avait demandé. Écris-lui le mot qui l'annonce,
      #{MAX_MOTS} mots maximum, dans ses mots à elle.

      Dis, dans cet ordre : ce qui change pour elle, où elle le trouve dans Terranova,
      et ce qu'elle peut aller vérifier.
      Termine EXACTEMENT par cette phrase, seule sur sa ligne :
      « #{I18n.t("builder.github.delivery_question")} »
      Puis signe « Nova », seul sur sa ligne.

      Ne parle pas du travail technique : ni du code, ni des tests, ni de la mise en ligne.
      Ne promets aucun délai. N'invente rien qui ne soit pas dans ce qui suit.
    TXT
    lignes << "SA DEMANDE : « #{demande.recording&.title} »\n#{demande.body&.to_plain_text.to_s.strip}"
    lignes << "CE QUI A ÉTÉ FAIT (notes de l'équipe, à TRADUIRE, jamais à recopier) :\n#{resume_de_pr(pr)}"
    if fautes.present?
      lignes << "Ta version précédente employait des mots que la personne ne comprendra pas : " \
                "#{fautes.join(", ")}. Recommence sans eux."
    end
    lignes.join("\n\n")
  end

  # Les trois sections qui portent du sens pour un utilisateur. « NON testé » en
  # fait partie À DESSEIN : ce qui n'a pas été éprouvé est exactement ce qu'on
  # doit éviter de promettre.
  SECTIONS_UTILES = [ "Ce que fait la PR", "Critères d'acceptation", "NON testé" ].freeze

  def resume_de_pr(pr)
    corps = pr[:body].to_s
    morceaux = SECTIONS_UTILES.filter_map { |titre| section(corps, titre) }
    ([ pr[:title] ] + morceaux).compact.join("\n\n").truncate(6_000)
  end

  def section(corps, titre)
    motif = /^#+\s*#{Regexp.escape(titre)}\s*$(.*?)(?=^#+\s|\z)/mi
    extrait = corps[motif, 1].to_s.strip
    extrait.present? ? "#{titre} :\n#{extrait}" : nil
  end

  # ── LES CAPTURES ────────────────────────────────────────────────────────────

  # Rend les blobs, DANS L'ORDRE des liens du corps de la PR — c'est l'ordre dans
  # lequel l'agent les a prises, donc celui qui raconte quelque chose. Un
  # téléchargement qui échoue saute le fichier et continue : perdre la troisième
  # capture ne doit pas coûter le mot de livraison.
  def rapatrier(corps_de_pr)
    chemins(corps_de_pr).filter_map { |chemin| blob_pour(chemin) }
  end

  def chemins(corps)
    trouves = corps.to_s.scan(LIEN).flatten
    # `uniq` APRÈS la concaténation : la même capture peut apparaître deux fois
    # (une fois en aperçu, une fois en lien), et on ne la joint qu'une fois.
    trouves.uniq.select { |c| EXTENSIONS.include?(File.extname(c).delete_prefix(".").downcase) }
           .first(MAX_CAPTURES)
  end

  def blob_pour(chemin)
    fichier = github.contents(chemin, ref: BRANCHE_CAPTURES)
    return sauter(chemin, "introuvable") if fichier.nil?

    contenu = fichier[:content].to_s
    return sauter(chemin, "trop lourde (#{contenu.bytesize} octets)") if contenu.bytesize > MAX_OCTETS
    return sauter(chemin, "vide") if contenu.empty?

    ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new(contenu), filename: File.basename(chemin),
      content_type: TYPES.fetch(File.extname(chemin).delete_prefix(".").downcase, "image/png"))
  rescue GithubClient::Error => e
    sauter(chemin, e.message)
  end

  def sauter(chemin, raison)
    Rails.logger.warn("[Builder/delivery] capture ignorée (#{raison}) : #{chemin}")
    nil
  end

  # Le corps du commentaire : le texte de Nova, puis les images, dans l'ordre.
  # AUCUN lien vers GitHub — le dépôt est privé, un lien mènerait à une page
  # d'erreur pour la personne à qui l'on s'adresse.
  def corps_html(texte, captures)
    pieces = captures.map do |blob|
      %(<action-text-attachment sgid="#{blob.attachable_sgid}" content-type="#{blob.content_type}" ) +
        %(filename="#{ERB::Util.html_escape(blob.filename.to_s)}"></action-text-attachment>)
    end
    "#{NovaHtml.format(texte)}#{pieces.join}"
  end

  # ── L'ÉCHO CÔTÉ GITHUB ──────────────────────────────────────────────────────

  # L'issue apprend que la boucle s'est refermée, avec le lien vers ce que la
  # personne a lu. `agent:done` reste : ce n'est pas au Builder de retirer
  # l'étiquette que le moteur nocturne a posée.
  def annoncer_sur_github(demande)
    return if demande.github_issue_number.blank?

    github.comment_issue(demande.github_issue_number,
                         I18n.t("builder.github.delivered_issue_comment",
                                url: url_de(demande.recording)))
  end
end
