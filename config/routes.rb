Rails.application.routes.draw do
  root "home#index"
  get "api", to: "api/handbooks#show", defaults: { format: :json }
  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      get "home", to: "home#show"
      resources :topics, only: %i[index show] do
        get :appearances, on: :member
        get :decisions, on: :member
      end
      resources :meetings, only: %i[index show] do
        get :agenda_items, on: :member
        get :documents, on: :member
        get :transcript, on: :member
      end
      resources :committees, only: %i[index show], param: :slug
      resources :officials, only: %i[index show] do
        get :votes, on: :member
      end
    end
  end
  get "about", to: "pages#about"
  # Short-lived synthetic diagnostics, created explicitly through crawlers:probes.
  get "crawler-probes/:token", to: "crawler_probes#show", as: :crawler_probe
  # OG image source — dev/test only. The rake task (og:generate) renders
  # this ERB directly via ApplicationController.renderer, so the HTTP route
  # is only needed for visual preview in development.
  unless Rails.env.production?
    get "og/default", to: "og#default"
  end
  # NOTE: when adding a new public resource, update Sitemaps::Catalog so the
  # new pages appear in /sitemap.xml. Internal nav links handle most crawler
  # discovery, but the sitemap is the explicit signal.
  # Archive navigation deliberately relies on ordinary links for this experiment;
  # the sitemap continues to advertise the canonical meeting detail pages.
  get "meetings/archive", to: "meeting_archives#index", as: :meeting_archive
  get "meetings/archive/:year/:month(/page/:page)", to: "meeting_archives#show", as: :meeting_archive_month,
    constraints: { year: /\d{4}/, month: /0[1-9]|1[0-2]/, page: /[1-9]\d*/ }
  resources :meetings, only: %i[index show]
  resources :committees, only: %i[index show], param: :slug
  get "organizations/:slug", to: "community_organizations#show", as: :community_organization, format: false
  get "elections/:year/candidates/:name", to: "council_candidates#show", as: :council_candidate,
    constraints: { year: /\d{4}/, name: /[^\/]+/ }, format: false
  get "members", to: redirect("/committees", status: 301), as: nil
  resources :members, only: %i[show] do
    member do
      get :record
      get :campaign
      get :issues
    end
    get "compare/:peer_id", action: :compare, on: :member, as: :compare
    get "recommendations", on: :member
  end
  get "topics/explore", to: "topics#explore", as: :topics_explore
  resources :topics, only: %i[index show]
  resources :applications, only: %i[new create edit update] do
    get :submitted, on: :collection
  end

  namespace :settings do
    resources :api_keys, only: %i[index new create destroy] do
      delete :revoke_all, on: :collection
    end
    resource :profile, only: %i[show], controller: "profile"
    resource :security, only: %i[show], controller: "security"
    resource :passkey_prompt, only: %i[destroy], controller: "passkey_prompts"
  end

  resource :session, only: %i[new create destroy], controller: "sessions", as: :public_session do
    get :magic_link, on: :collection
    post :magic_link, on: :collection
    post :resend_expired_magic_link, on: :collection
  end

  resource :reauthentication, only: %i[new], controller: "reauthentications" do
    post :passkey_options
    post :passkey
    post :magic_link
  end

  resources :passkeys, only: %i[update destroy] do
    collection do
      post :registration_options
      post :registration
      post :authentication_options
      post :authentication
    end
  end

  get "candidate-portraits/:id", to: "candidate_portraits#show", as: :candidate_portrait
  get "sitemap.xml", to: "sitemaps#show", as: :sitemap, defaults: { format: :xml }

  get "admin" => "admin/dashboard#show", as: :admin_root

  scope :admin do
    resources :council_formal_sources, only: %i[index show new create edit update], controller: "admin/council_formal_sources", as: :admin_council_formal_sources
    resources :campaign_sources, only: %i[index show new create edit update], controller: "admin/campaign_sources", as: :admin_campaign_sources do
      patch :attendance, on: :member
      post :analyze, on: :member
      post :read_questionnaire, on: :collection
      resources :statements, only: :update, controller: "admin/campaign_statement_reviews"
    end
    resources :elections, only: :index, controller: "admin/elections", as: :admin_elections
    scope "elections/:year", as: :admin_election do
      post "find_forums", to: "admin/elections#find_forums", as: :find_forums
      post "find_htr", to: "admin/elections#find_htr", as: :find_htr
      resources :candidate_lists, path: "candidate_list", only: %i[new create edit update destroy], controller: "admin/election_candidate_lists"
    end
    resource :campaign_forum, only: %i[new create], controller: "admin/campaign_forums", as: :admin_campaign_forum do
      get :desk
      get :recording
      post :captions
    end

    resource :site_settings, only: %i[show update], controller: "admin/site_settings", as: :admin_site_settings

    resources :users, only: %i[index show new create destroy], controller: "admin/users" do
      member do
        patch :approve
        patch :reject
        patch :toggle_admin
        patch :disable
        delete :revoke_session
        delete :revoke_all_sessions
      end
    end

    resources :membership_applications, only: %i[destroy], controller: "admin/membership_applications", as: :admin_membership_applications

    resources :audit_events, only: %i[index], controller: "admin/audit_events", as: :admin_audit_events

    resources :knowledge_sources, controller: "admin/knowledge_sources", as: :admin_knowledge_sources do
      post :reingest, on: :member
    end

    resource :summaries, only: [ :show ], controller: "admin/summaries", as: :admin_summaries do
      post :regenerate_all, on: :collection
      post :regenerate_one, on: :collection
    end

    resource :jobs, only: [ :show ], controller: "admin/jobs", as: :admin_jobs do
      post :retry_failed, on: :member
      post :retry_all_failed, on: :collection
      delete :discard_failed, on: :member
      post :clear_completed, on: :collection
    end

    resources :topics, only: %i[index show update], controller: "admin/topics", as: :admin_topics do
      collection do
        get :search
        post :bulk_update
      end
      member do
        get :mention_preview
        get :merge_candidates, to: "admin/topic_repairs#merge_candidates"
        get :impact_preview, to: "admin/topic_repairs#impact_preview"
        post :merge_from_repair, to: "admin/topic_repairs#merge"
        post :merge_away_from_repair, to: "admin/topic_repairs#merge_away"
        post :topic_to_alias, to: "admin/topic_repairs#topic_to_alias"
        post :flip_alias, to: "admin/topic_repairs#flip_alias"
        post :move_alias, to: "admin/topic_repairs#move_alias"
        patch :update_alias, to: "admin/topic_repairs#update_alias"
        post :promote_alias, to: "admin/topic_repairs#promote_alias"
        delete :remove_alias, to: "admin/topic_repairs#remove_alias"
        post :retire, to: "admin/topic_repairs#retire"
        post :approve
        post :block
        post :unblock
        post :needs_review
        post :pin
        post :unpin
        post :merge
        post :create_alias
      end
    end

    resources :topic_blocklists, only: %i[index create destroy], controller: "admin/topic_blocklists", as: :admin_topic_blocklists

    resources :redirects, except: :show, controller: "admin/redirects", as: :admin_redirects

    resources :committees, controller: "admin/committees", as: :admin_committees do
      member do
        post :create_alias
        delete :destroy_alias
      end
    end

    resources :members, only: %i[index show], controller: "admin/members", as: :admin_members do
      resources :civic_relationships, only: %i[new create edit update], controller: "admin/civic_relationships"

      member do
        post :create_alias
        delete :destroy_alias
        post :merge
      end
    end

    resources :meetings, only: %i[index show], controller: "admin/meetings", as: :admin_meetings

    resources :prompt_templates, controller: "admin/prompt_templates", as: :admin_prompt_templates, only: [ :index, :edit, :update ] do
      member do
        get :diff
        post :test_run
      end
    end

    resources :job_runs, controller: "admin/job_runs", as: :admin_job_runs, only: [ :index, :create ] do
      collection do
        get :count
      end
    end

    resources :generated_images, controller: "admin/generated_images", only: [ :create ] do
      collection do
        post :regenerate
        post :disable
      end
    end

    resource :transcript_imports, only: %i[show create], controller: "admin/transcript_imports", as: :admin_transcript_imports do
      post :check_url
    end

    get "search", to: "admin/searches#index", as: :admin_search
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check
end
