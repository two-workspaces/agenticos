# AgenticOS API and background worker on Railway: upstream's backend image, pinned. One image
# for both services; AGENTICOS_SERVICE picks the role ("api" or "worker"). The wrapper adds
# what Railway needs: migrations and a one-time owner setup on start, sign-up closed to
# invitations, a dual-stack listener, and a notice page instead of a crash loop when the plan
# is too small or a variable is wrong. Bump together with Dockerfile.web (same release).
FROM ghcr.io/vstorm-co/agenticos-backend:1.101.0

USER root
COPY --chmod=0755 railway-entrypoint.sh /usr/local/bin/railway-entrypoint.sh
# 0755, not 0644: --chmod applies to the directory COPY creates too, which needs x to be read.
COPY --chmod=0755 railway/notice.py railway/serve.py railway/first_boot.py railway/db_ready.py /app/railway/

USER appuser
WORKDIR /app
ENTRYPOINT ["/usr/local/bin/railway-entrypoint.sh"]
CMD []
