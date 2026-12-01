# ISC-1181 (#1186) — LA BASE DES JOBS DE LA FABRICATION : RIEN N'ÉCHOUE EN SILENCE.
#
# Ces quatre jobs parlent à GitHub et à Claude, de nuit, sans personne devant
# l'écran. Un échec muet y coûte exactement ce qu'il coûtait avant le Builder :
# une demande qui n'avance plus, et personne pour savoir pourquoi. D'où TROIS
# destinations pour chaque échec, et pas une :
#
#   • `Rails.logger.error` — pour qui lit les journaux ;
#   • `Sentry.capture_exception` — pour qu'on l'apprenne sans les lire ;
#   • une LIGNE DATÉE DANS `builder_notes` — pour que les bâtisseurs la voient
#     sur la fiche, là où ils travaillent déjà. C'est la seule des trois qu'ils
#     rencontreront sans rien chercher.
#
# ── CE QUI SE REJOUE, ET CE QUI NE SE REJOUE PAS ─────────────────────────────
# `GithubClient::TransientError` seulement : 5xx, 429 et les pannes de socket.
# Un 422 (« l'étiquette n'existe pas »), un 404 ou un 403 rejoués trois fois
# restent ce qu'ils sont, et le rejeu ne fait qu'ajouter du délai à un échec
# certain — tout en risquant, sur les jobs qui écrivent, de doubler un
# commentaire. L'absence de configuration (`NotConfigured`) n'est même pas une
# erreur : elle est attrapée, journalisée en une ligne, et le job s'arrête.
class BuilderGithubJob < ApplicationJob
  queue_as :default

  retry_on GithubClient::TransientError, attempts: 3, wait: :polynomially_longer

  private

  def github = @github ||= GithubClient.new

  # L'URL PUBLIQUE d'une demande. Un job n'a pas de requête, donc pas d'hôte :
  # on prend celui du mailer, qui est le seul endroit de l'application où
  # « comment on nous atteint de l'extérieur » est déjà configuré, par
  # environnement. Un lien relatif dans une issue GitHub ne mène nulle part.
  def url_de(recording)
    options = Rails.application.config.action_mailer.default_url_options || {}
    Rails.application.routes.url_helpers.builder_request_url(recording, **options.reverse_merge(host: "localhost"))
  end

  # Le tour complet d'un job : le hub courant posé (les notifications et la
  # visibilité en dépendent), et tout échec traité une seule fois, ici.
  def avec_garde(demande, etape)
    recording = demande&.recording
    Current.hub = recording&.bucket&.hub
    yield
  rescue GithubClient::NotConfigured
    Rails.logger.info("[Builder/#{etape}] GitHub non configuré — demande ##{demande&.id} ignorée")
    nil
  rescue GithubClient::TransientError
    # Rejouée par `retry_on` : on ne l'écrit PAS dans les notes, sans quoi trois
    # tentatives laisseraient trois lignes pour un seul incident.
    raise
  rescue StandardError => e
    signaler(demande, etape, e)
    nil
  ensure
    Current.hub = nil
  end

  # ISC-1181 — aucun secret dans ce qui est écrit. Le message d'une
  # `GithubClient::Error` ne porte que statut, verbe, chemin et le `message` de
  # GitHub (le jeton ne voyage que dans l'en-tête `Authorization`) ; on le
  # TRONQUE malgré tout, parce qu'une note interne n'est pas un journal.
  MESSAGE_MAX = 200

  def signaler(demande, etape, erreur)
    Rails.logger.error("[Builder/#{etape}] demande ##{demande&.id} — #{erreur.class} #{erreur.message}")
    if defined?(Sentry) && Sentry.respond_to?(:initialized?) && Sentry.initialized?
      Sentry.capture_exception(erreur)
    end
    demande&.note_interne!(I18n.t("builder.github.failure_note",
                                  step: I18n.t("builder.github.steps.#{etape}", default: etape.to_s),
                                  date: I18n.l(Time.current, format: :short),
                                  message: erreur.message.to_s.truncate(MESSAGE_MAX)))
  rescue StandardError => e
    Rails.logger.error("[Builder/#{etape}] impossible de signaler l'échec : #{e.class} #{e.message}")
    nil
  end
end
