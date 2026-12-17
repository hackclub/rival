// Ties the browser's PostHog to the signed-in person (loaded by app/views/layouts/_posthog.html.erb; without
// it, all of this does nothing). Signed in, you're identified by your user id, the same distinct id the
// server's events use, so what you did before signing in joins up with what you do after. Signing out
// forgets you, so the next person on a shared computer starts fresh.

addEventListener("turbo:load", () => {
  const userId = document.body.dataset.posthogUserId
  if (userId && window.posthog?.get_distinct_id() !== userId) window.posthog.identify(userId)
})

addEventListener("submit", ({ target }) => {
  if (target.matches("[data-posthog-reset]")) window.posthog?.reset()
}, true)
