# ISC-210.2/.3/.6/.7 — jetons signés du portail My Semisto (lien magique).
#
# Doctrine (parité §2, revue Advisor) : le jeton porte L'IDENTITÉ SEULE (member_id),
# jamais de droits — les droits sont résolus live à chaque requête. Stateless,
# non-révocable avant expiration ⇒ expirations courtes et purposes stricts.
#
# Trois émissions :
#   - login_link          : demande de lien par email          → 72 h
#                           (invitation à un stage : 7 j, l'e-mail n'est pas attendu)
#   - one_click (Academio): liens directs depuis les emails     → 21 j
#   - impersonation (admin): prise d'identité (émission It.6)    → 5 min
#
# La vérification accepte les purposes :member_login ET :member_impersonation ;
# tout autre purpose (ou signature/expiration invalide) est refusé.
module MySemisto
  module Token
    LOGIN_PURPOSE         = :member_login
    IMPERSONATION_PURPOSE = :member_impersonation

    LOGIN_TTL         = 72.hours
    INVITATION_TTL    = 7.days
    ONE_CLICK_TTL      = 21.days
    IMPERSONATION_TTL = 5.minutes

    module_function

    # Verifier dédié (salt :member_login) — dérivé de secret_key_base.
    def verifier
      Rails.application.message_verifier(:member_login)
    end

    # Lien de connexion classique (demande par email). 72 h par défaut.
    def login_link(member, expires_in: LOGIN_TTL)
      verifier.generate({ member_id: member.id }, purpose: LOGIN_PURPOSE, expires_in: expires_in)
    end

    # Lien « un clic » 21 j embarqué dans les emails Academio (redirect vers une
    # activité). Utilisé par une itération ultérieure ; l'API est posée ici.
    def generate_one_click_token(member, redirect: nil)
      payload = { member_id: member.id }
      payload[:redirect] = redirect if redirect.present?
      verifier.generate(payload, purpose: LOGIN_PURPOSE, expires_in: ONE_CLICK_TTL)
    end

    # Impersonation admin (émission = It.6). La vérification est déjà branchée.
    def generate_impersonation_token(member)
      verifier.generate({ member_id: member.id }, purpose: IMPERSONATION_PURPOSE, expires_in: IMPERSONATION_TTL)
    end

    # Retourne le Member résolu LIVE, ou nil si jeton absent/invalide/expiré/
    # purpose étranger. Les deux purposes valides sont acceptés.
    def verify(token)
      return nil if token.blank?

      payload = verify_with_purpose(token, LOGIN_PURPOSE) ||
                verify_with_purpose(token, IMPERSONATION_PURPOSE)
      return nil unless payload

      member_from(payload)
    end

    # P.0 — vérification qui EXPOSE le purpose, pour que le gating opt-in laisse
    # passer l'impersonation admin (outil d'administration) même sur un membre OFF,
    # tout en refusant login/one-click d'un membre désactivé. Retourne
    # [member, purpose] avec purpose ∈ {LOGIN_PURPOSE, IMPERSONATION_PURPOSE}, ou
    # [nil, nil] si le jeton est absent/invalide/expiré/étranger.
    def verify_returning_purpose(token)
      return [ nil, nil ] if token.blank?

      if (payload = verify_with_purpose(token, LOGIN_PURPOSE))
        [ member_from(payload), LOGIN_PURPOSE ]
      elsif (payload = verify_with_purpose(token, IMPERSONATION_PURPOSE))
        [ member_from(payload), IMPERSONATION_PURPOSE ]
      else
        [ nil, nil ]
      end
    end

    def member_from(payload)
      member_id = payload[:member_id] || payload["member_id"]
      Member.find_by(id: member_id)
    end

    # Le redirect embarqué (one-click), s'il y en a un. nil sinon.
    def redirect_for(token)
      payload = verify_with_purpose(token, LOGIN_PURPOSE)
      payload && (payload[:redirect] || payload["redirect"])
    end

    def verify_with_purpose(token, purpose)
      verifier.verify(token, purpose: purpose)
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      nil
    end
  end
end
