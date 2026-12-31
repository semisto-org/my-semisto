# Remplit les aperçus des liens d'un message (#1445), APRÈS l'envoi : la
# requête de l'auteur ne part jamais chercher une page sur le web. La carte est
# en cache par URL (`LinkPreview`) ; une fois prête, la ligne est rediffusée et
# l'aperçu apparaît en direct dans le fil.
class LinkPreviewJob < ApplicationJob
  queue_as :default

  # Le message a pu disparaître entre l'envoi et le job : rien à faire.
  discard_on ActiveJob::DeserializationError

  def perform(message, url)
    # Le message a changé de lien entre-temps, ou l'auteur a masqué l'aperçu.
    return if message.link_preview_masque? || message.premier_lien_externe != url

    previews = message.liens_externes.map do |link|
      LinkPreview.pour(link).tap { |preview| preview.rafraichir! if preview.a_rafraichir? }
    end
    return if previews.none?(&:ready?)

    message.update_columns(link_preview_id: previews.first.id) if previews.first.ready?
    message.diffuser_apercu
  end
end
