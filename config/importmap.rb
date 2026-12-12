# Pin npm packages by running ./bin/importmap

pin "application", preload: "application"
pin "resident", preload: "resident"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
# The admin entry point eagerly registers the entire set. Resident pages
# import individual controllers when their markup appears, including via Turbo.
pin_all_from "app/javascript/controllers", under: "controllers", preload: "application"
