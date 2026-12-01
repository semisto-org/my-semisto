# Vague DEVIS (réponse 1 de Michael, 2026-08-12) — « Ce qui part au porteur : un
# courriel avec un lien vers sa page. »
#
# Pas de PDF en pièce jointe, pas de montant enfoui dans un fil de discussion :
# un courriel court qui annonce la proposition, en donne le total, et emmène le
# porteur là où elle se lit en entier et s'accepte — sa page « Mon jardin ».
#
# Le lien est un jeton UN CLIC de 21 jours (`MySemisto::Token`) : le porteur
# n'a ni mot de passe à retenir ni compte à créer, et le jeton ne porte que son
# identité — les droits sont résolus live à chaque requête.
class ConceptioMailer < ApplicationMailer
  def quote_to_holder(quote_recording, holder)
    @recording = quote_recording
    @quote = quote_recording.recordable
    @design = quote_recording.bucket
    @document = QuoteDocument.new(quote_recording)
    @contact = holder.contact
    @member = @contact&.member
    return if @contact&.email.blank?

    @portal_url = one_click_url(@member, @design)

    mail(to: @contact.email,
         reply_to: @document.issuer&.email.presence,
         subject: t("mailers.conceptio.quote.subject", project: @design.name))
  end

  private

  # Le lien qui ouvre SA page. Nil si le contact n'a pas encore de compte membre
  # rapproché : le courriel part quand même (il annonce la proposition), mais
  # sans bouton — mieux vaut un courriel sans lien qu'un lien qui échoue.
  def one_click_url(member, design)
    return nil if member.nil?
    redirect = "/designs/#{design.id}"
    token = MySemisto::Token.generate_one_click_token(member, redirect: redirect)
    MySemisto::Routing.verify_url(token: token, redirect: redirect)
  end
end
