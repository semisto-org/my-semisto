# La page de paiement vit chez Stripe, sur `checkout.stripe.com`. On en sort bien
# du site — c'est le but — mais `allow_other_host: true` sur une URL qu'on n'a pas
# relue enverrait le payeur n'importe où le jour où la réponse change ou est
# falsifiée. On exige donc que la destination soit un hôte Stripe : le schéma DOIT
# être https et l'hôte appartenir au domaine (`end_with?` sur le point final, sinon
# `checkout.stripe.com.attaquant.net` passerait). Partagé par la page /payer et la
# page d'adhésion /adherer.
module StripeCheckoutRedirect
  HOTES_STRIPE = %w[checkout.stripe.com].freeze

  private

  def stripe_checkout_url?(url)
    uri = URI.parse(url.to_s)
    uri.scheme == "https" && HOTES_STRIPE.any? { |h| uri.host == h || uri.host.to_s.end_with?(".#{h}") }
  rescue URI::InvalidURIError
    false
  end
end
