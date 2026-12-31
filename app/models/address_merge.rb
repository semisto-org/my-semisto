# 2026-10-21 — FUSIONNER DEUX FICHES D'UNE MÊME PERSONNE en disant QUELLE ADRESSE
# reste la principale (`garder`), quelle que soit la fiche qui porte le compte.
#
# Retour de Michael sur les doublons : pour les anciens du collectif, c'est
# l'adresse PERSO qui reste — leur @semisto.org n'existe plus. Or le compte vit
# souvent sous l'@semisto.org. La fiche qui a le compte survit donc toujours
# (on ne détruit jamais un compte ici), puis l'adresse à garder en devient la
# principale (« Rendre principale »).
#
# `oublier: true` — l'adresse absorbée ne reste PAS en secondaire : une boîte
# fermée n'a pas à ouvrir la porte, et une @semisto.org doit pouvoir être
# rendue à une future personne (mêmes initiales).
class AddressMerge
  class Error < StandardError; end

  attr_reader :garder, :absorber

  def initialize(garder_email:, absorber_email:, oublier: false, acteur: nil)
    @garder = Member.find_by_any_email(garder_email) or raise Error, "GARDER : aucune fiche avec #{garder_email}"
    @absorber = Member.find_by(email: absorber_email.to_s.strip.downcase) or raise Error, "ABSORBER : aucune fiche avec l'adresse principale #{absorber_email}"
    raise Error, "les deux adresses désignent la même fiche" if @garder == @absorber
    @kept_address = garder_email.to_s.strip.downcase
    @absorbed_address = @absorber.email
    @forget = oublier
    @actor = acteur
  end

  def mode
    if garder.user && absorber.user then :comptes
    elsif absorber.user then :fiche_vers_compte
    else :fiches
    end
  end

  def description
    rest = @forget ? "est oubliée (elle ne sert plus)" : "devient une adresse secondaire"
    base = "#{@kept_address} devient (ou reste) l'adresse principale ; #{@absorbed_address} #{rest}."
    case mode
    when :comptes then "Fusion de COMPTES (#549). #{base}"
    when :fiche_vers_compte then "Fusion de FICHES, le compte de #{@absorbed_address} est gardé. #{base}"
    else "Fusion de FICHES. #{base}"
    end
  end

  def perform!
    person = Member.transaction do
      survivor =
        case mode
        when :comptes
          raise Error, "les deux fiches ont un compte : il faut ACTEUR=<ton adresse>" unless @actor
          UserMerge.new(survivor: garder.user, absorbed: absorber.user, actor: @actor, keep_email_for_login: true).perform!
          garder
        when :fiche_vers_compte
          MemberMerge.new(survivor: absorber, absorbed: garder, actor: @actor).perform!
        else
          MemberMerge.new(survivor: garder, absorbed: absorber, actor: @actor).perform!
        end
      survivor = survivor.reload
      if survivor.email != @kept_address
        survivor.secondary_emails.find_by!(email: @kept_address).make_primary!
      end
      survivor.secondary_emails.where(email: @absorbed_address).destroy_all if @forget
      survivor.reload
    end
    person
  end
end
