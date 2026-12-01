# ISC-1174 (#1186) — PLANIFIÉ → L'ISSUE NOCTURNE, RÉDIGÉE PAR NOVA.
#
# Le pont entre « on va le faire » et « quelqu'un peut le faire cette nuit ».
# Avant lui, « Planifié » ne déclenchait rien : il fallait qu'un humain relise
# la demande, ouvre le dépôt et écrive à la main les six sections qu'exige la
# porte `agent:ready`.
#
# ── L'IDEMPOTENCE, ET POURQUOI ELLE EST SOUS VERROU ──────────────────────────
# Une issue créée deux fois est un dégât qu'on ne peut pas défaire proprement :
# l'agent nocturne traiterait les deux, et deux PR feraient le même travail. La
# rédaction dure des minutes ; entre son début et sa fin, un bâtisseur peut
# cliquer « Rédiger l'issue », la file peut rejouer le job, l'API peut être
# appelée. D'où deux gardes : une lecture bon marché AVANT (ne rien dépenser
# pour rien) et un `with_lock` APRÈS, qui est le seul qui compte.
class BuilderIssueDraftJob < BuilderGithubJob
  # ISC-1186 / DoD — le mode « brouillon seulement » : Nova rédige, le texte
  # part dans les journaux, RIEN n'est créé sur GitHub. C'est ce qui permet de
  # juger la qualité d'une rédaction en développement, avec le vrai modèle et le
  # vrai dépôt, sans polluer le suivi de l'équipe.
  def self.dry_run_par_defaut? = ENV["BUILDER_ISSUE_DRY_RUN"].to_s == "1"

  def perform(builder_request_id, dry_run: nil)
    demande = BuilderRequest.find_by(id: builder_request_id) or return
    return if demande.recording.nil?
    # La garde bon marché : ne pas payer une rédaction pour une issue qui existe.
    return unless demande.issue_draftable?

    avec_garde(demande, :draft) do
      rediger(demande, dry_run.nil? ? self.class.dry_run_par_defaut? : dry_run)
    end
  end

  private

  def rediger(demande, dry_run)
    brouillon = BuilderIssueDrafter.new(demande, client: github).draft
    return echec_de_redaction(demande, brouillon) if brouillon.failed?
    return journaliser_le_brouillon(demande, brouillon) if dry_run

    publier(demande, brouillon)
  end

  # ISC-1174 — LA PORTE DE COMPLÉTUDE NE BLOQUE PAS LA CRÉATION, elle décide de
  # L'ÉTIQUETTE. Une issue incomplète existe quand même : elle porte
  # `agent:needs-info` (l'agent nocturne la saute, c'est le comportement voulu)
  # et une ligne dit aux bâtisseurs ce qui lui manque. Ne pas la créer du tout
  # aurait perdu le travail de rédaction et laissé la demande sans trace.
  def publier(demande, brouillon)
    etiquettes = [ BuilderRequest::LABEL_SOURCE,
                   brouillon.complete? ? BuilderRequest::LABEL_READY : BuilderRequest::LABEL_NEEDS_INFO ]
    issue = nil
    demande.with_lock do
      demande.reload
      next if demande.github_issue_number.present?

      issue = github.create_issue(title: BuilderIssueDrafter.titre_complet(brouillon.title, demande),
                                  body: corps_complet(demande, brouillon), labels: etiquettes)
      demande.update!(github_issue_number: issue["number"], github_issue_url: issue["html_url"])
    end
    return if issue.nil?

    tracer(demande, issue, brouillon)
  end

  def tracer(demande, issue, brouillon)
    unless brouillon.complete?
      demande.note_interne!(I18n.t("builder.github.incomplete_note",
                                   sections: brouillon.missing.to_sentence(locale: :fr)))
    end
    demande.recording.record_event!(actor: User.nova, action: BuilderRequest::EVENT_ISSUE_OPENED,
                                    details: { issue: issue["number"], ready: brouillon.complete? })
    prevenir_lauteur(demande)
  end

  # Le mot à l'auteur est COMPOSÉ PAR LE CODE, pas par le modèle : il ne contient
  # aucun fait qu'un modèle aurait à trouver, et il ne doit promettre aucune date
  # (le savoir de ton l'interdit — autant ne pas laisser la tentation).
  # `comment!` fait le reste : il abonne Nova et prévient l'auteur.
  def prevenir_lauteur(demande)
    demande.recording.comment!(creator: User.nova, summon: false,
                               body: I18n.t("builder.github.planned_comment_html"))
  end

  # Le pied de l'issue : d'où elle vient, qui l'a demandée, combien attendent.
  # L'agent nocturne n'a que l'issue — sans ce lien, il ne peut pas remonter à
  # la personne, et personne ne peut vérifier qu'on a répondu à SA demande.
  def corps_complet(demande, brouillon)
    origine = I18n.t("builder.github.issue_footer",
                     url: url_de(demande.recording),
                     name: demande.recording.creator&.full_name,
                     count: demande.votes_count)
    "#{brouillon.body}\n\n---\n#{origine}\n"
  end

  def echec_de_redaction(demande, brouillon)
    Rails.logger.error("[Builder/draft] demande ##{demande.id} — rédaction abandonnée : #{brouillon.failure}")
    demande.note_interne!(I18n.t("builder.github.draft_failed_note",
                                 date: I18n.l(Time.current, format: :short),
                                 message: brouillon.failure.to_s.truncate(MESSAGE_MAX)))
    nil
  end

  # Le brouillon, tel quel, dans les journaux — et NULLE PART ailleurs. C'est le
  # mode qui sert à juger la qualité avant de brancher la boucle en production.
  def journaliser_le_brouillon(demande, brouillon)
    Rails.logger.info(<<~TXT)
      [Builder/draft] BROUILLON SEULEMENT — demande ##{demande.id}
      complète : #{brouillon.complete?}#{brouillon.missing.any? ? " (manque : #{brouillon.missing.join(", ")})" : ""}
      TITRE: #{BuilderIssueDrafter.titre_complet(brouillon.title, demande)}

      #{brouillon.body}
    TXT
    brouillon
  end
end
