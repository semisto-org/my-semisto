# ISC-1175/1179 (#1186) — LA SYNC HORAIRE : EN COURS, PUIS LIVRÉ QUAND C'EST DÉPLOYÉ.
#
# Une fois l'issue ouverte, personne ne va la surveiller. Ce job est l'œil : une
# fois par heure, il lit l'état des issues ouvertes par le Builder et fait
# avancer la demande côté utilisateur.
#
# ── POURQUOI « FUSIONNÉE » NE SUFFIT PAS À DIRE « LIVRÉ » ────────────────────
# C'est LA décision de la tranche (D5, Michael 2026-09-09). Une PR fusionnée
# n'est pas en ligne : entre la fusion et le déploiement, il y a un build, et il
# peut échouer. Annoncer « Livré » à quelqu'un qui va regarder et ne rien voir
# est pire que ne rien annoncer — c'est ce qui apprend aux gens à ne plus croire
# les notifications. La preuve exigée est donc : `compare(merge_commit_sha,
# SOURCE_COMMIT)` ∈ {identical, ahead}, c'est-à-dire « la révision qui tourne
# CONTIENT cette fusion ».
#
# `SOURCE_COMMIT` est nul en local et en test, et c'est attendu (Coolify
# l'injecte au conteneur). Nul → on ne livre JAMAIS par défaut : on journalise
# « révision inconnue » et on passe. Le défaut du doute est le silence.
class BuilderGithubSyncJob < BuilderGithubJob
  # Les deux seuls statuts d'où la fabrication peut faire bouger quelque chose.
  # `delivered` n'y est pas : une demande livrée n'a plus rien à apprendre de
  # son issue, et l'y laisser aurait rendu le job non idempotent par nature.
  SUIVIS = %w[planned in_progress].freeze

  def perform
    unless GithubClient.configured?
      Rails.logger.info("[Builder/sync] GitHub non configuré — rien à suivre")
      return
    end

    demandes.find_each { |demande| suivre(demande) }
  end

  private

  def demandes
    BuilderRequest.where(status: SUIVIS).where.not(github_issue_number: nil).includes(:recording)
  end

  def suivre(demande)
    avec_garde(demande, :sync) do
      numero = demande.github_issue_number
      issue = github.issue(numero)
      return if issue.blank?

      etiquettes = Array(issue["labels"]).map { |l| l.is_a?(Hash) ? l["name"].to_s : l.to_s }
      prs = github.pulls_for_issue(numero)
      # L'ORDRE COMPTE : « en cours » d'abord, parce que le graphe exige de
      # passer par là avant « livré ». Une PR fusionnée sur une demande encore
      # « Planifié » doit donc franchir les deux pas dans la même passe.
      marquer_en_cours(demande, etiquettes, prs)
      livrer_si_deploye(demande, issue, prs)
      relayer_la_question(demande, etiquettes, numero)
      demande.update_column(:github_synced_at, Time.current)
    end
  end

  # (a) — quelqu'un est dessus. Deux signaux, l'un OU l'autre : l'étiquette que
  # l'agent nocturne pose en démarrant, et l'existence d'une PR ouverte qui
  # référence l'issue (un humain qui travaille sans poser d'étiquette).
  def marquer_en_cours(demande, etiquettes, prs)
    return unless demande.status == "planned"

    ouverte = prs.find { |pr| pr[:state] == "open" }
    return unless etiquettes.include?(BuilderRequest::LABEL_IN_PROGRESS) || ouverte

    demande.update_column(:github_pr_number, ouverte[:number]) if ouverte
    demande.transition!(to: "in_progress", by: User.nova,
                        note: I18n.t("builder.github.in_progress_note"))
  end

  # (b) — fusionnée ET déployée. Le job de livraison est enfilé plutôt
  # qu'exécuté ici : il appelle Claude, télécharge des images, et la sync doit
  # rester une passe courte sur des dizaines de demandes.
  def livrer_si_deploye(demande, issue, prs)
    return unless issue["state"] == "closed"

    fusionnee = prs.find { |pr| pr[:merged] } or return
    revision = ENV["SOURCE_COMMIT"].presence
    if revision.blank?
      Rails.logger.info("[Builder/sync] demande ##{demande.id} — révision inconnue, livraison non détectable")
      return
    end
    return unless deploye?(fusionnee[:merge_commit_sha], revision)

    demande.update_column(:github_pr_number, fusionnee[:number])
    BuilderDeliveryJob.perform_later(demande.id, fusionnee[:number])
  end

  # « La révision qui tourne contient la fusion » : `identical` (c'est
  # exactement elle) ou `ahead` (elle est en amont de ce qui tourne). `behind` et
  # `diverged` disent l'inverse — le déploiement n'a pas encore embarqué la
  # fusion, ou il est parti d'ailleurs.
  DEPLOYE = %w[identical ahead].freeze

  def deploye?(sha_de_fusion, revision)
    return false if sha_de_fusion.blank?

    DEPLOYE.include?(github.compare(sha_de_fusion, revision))
  end

  # (c) — l'agent nocturne a une question. Déléguée à son propre job : elle
  # appelle Claude, et la sync ne doit pas tenir un modèle au bout du fil
  # pendant qu'elle parcourt les autres demandes.
  def relayer_la_question(demande, etiquettes, numero)
    return unless (etiquettes & [ BuilderRequest::LABEL_NEEDS_INFO, BuilderRequest::LABEL_BLOCKED ]).any?
    return if demande.question_en_attente?

    depuis = demande.github_synced_at
    nouveaux = github.issue_comments(numero, since: depuis)
    dernier = nouveaux.last or return

    BuilderQuestionRelayJob.perform_later(demande.id, dernier["id"], dernier["body"].to_s)
  end
end
