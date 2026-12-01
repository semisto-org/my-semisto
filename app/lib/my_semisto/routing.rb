# ISC-210.1 — construction d'URL du portail HORS contexte requête (mailer). Le
# helper `my_semisto_path` (concern MySemistoRouting) couvre les vues ; ce module
# couvre les mails, où il n'y a ni request ni host. Même règle de préfixe :
#   - host dédié (MY_SEMISTO_HOST présent) → racine ("/auth/verify")
#   - sinon                                → préfixe "/my" ("/my/auth/verify")
module MySemisto
  module Routing
    module_function

    # Étape 8 — nil une fois l'adresse unique en place (`Adresse`).
    def dedicated_host = Adresse.portail_dedie

    # URL absolue de vérification (posée dans l'email de connexion).
    def verify_url(token:, redirect: nil)
      params = { token: token }
      params[:redirect] = redirect if redirect.present?
      query = params.to_query

      if (host = dedicated_host)
        "https://#{host}/auth/verify?#{query}"
      else
        "#{app_base_url}/my/auth/verify?#{query}"
      end
    end

    # URL absolue de l'accueil du portail (posée dans l'email de bienvenue d'un
    # nouveau membre — Epic #355 P2). Même règle de préfixe.
    def home_url
      if (host = dedicated_host)
        "https://#{host}/"
      else
        "#{app_base_url}/my"
      end
    end

    # URL absolue de « Mes Semos » (email d'un transfert reçu, ISC-1609).
    def semos_url
      if (host = dedicated_host)
        "https://#{host}/semos"
      else
        "#{app_base_url}/my/semos"
      end
    end

    # URL absolue d'une nouvelle du mois (e-mail envoyé aux membres).
    def nouvelle_url(recording_id)
      if (host = dedicated_host)
        "https://#{host}/news/#{recording_id}"
      else
        "#{app_base_url}/my/news/#{recording_id}"
      end
    end

    # URL absolue de la fiche activité du portail (posée dans la notif Slack de
    # dépôt de documents, hors contexte requête). Même règle de préfixe.
    def activity_url(activity_id)
      if (host = dedicated_host)
        "https://#{host}/academy/#{activity_id}"
      else
        "#{app_base_url}/my/academy/#{activity_id}"
      end
    end

    # URL absolue de l'espace Semisto Experience du formateur (emails).
    def experience_url
      if (host = dedicated_host)
        "https://#{host}/experience"
      else
        "#{app_base_url}/my/experience"
      end
    end

    # URL absolue d'une page des Carnets (`path` : "", "/requests"…), posée
    # dans les emails des propositions (2026-10-23).
    def carnets_url(path = "")
      if (host = dedicated_host)
        "https://#{host}/notebooks#{path}"
      else
        "#{app_base_url}/my/notebooks#{path}"
      end
    end

    # URL absolue d'une page de la marketplace (`path` : "", "/12"…), posée
    # dans les emails de la modération (2026-10-28).
    def marketplace_url(path = "")
      if (host = dedicated_host)
        "https://#{host}/marketplace#{path}"
      else
        "#{app_base_url}/my/marketplace#{path}"
      end
    end

    # URL absolue d'une page des Food Forest Heroes (`path` : "", "/12"…),
    # posée dans l'API et les emails des missions (2026-11-03).
    def missions_url(path = "")
      if (host = dedicated_host)
        "https://#{host}/missions#{path}"
      else
        "#{app_base_url}/my/missions#{path}"
      end
    end

    # Base http(s)://host[:port] dérivée des default_url_options du mailer.
    def app_base_url
      opts   = ActionMailer::Base.default_url_options || {}
      scheme = opts[:protocol].presence || "http"
      host   = opts[:host].presence || "localhost"
      host   = "#{host}:#{opts[:port]}" if opts[:port].present?
      "#{scheme}://#{host}"
    end
  end
end
