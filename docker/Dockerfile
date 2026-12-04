# syntax=docker/dockerfile:1

FROM ruby:3.4.13-alpine3.24 AS base

# Stage 1: installs gems and npm packages
FROM base AS builder

RUN set -ex

ENV APP_HOME=/usr/src/app
WORKDIR $APP_HOME

RUN apk --update-cache upgrade \
 && apk --no-cache add \
                   bash \
                   build-base \
                   curl \
                   git \
                   nodejs \
                   postgresql-dev \
                   yaml-dev \
                   yarn

RUN apk add --no-cache --upgrade \
    ca-certificates \
    ca-certificates-bundle

RUN node -e 'const [major, minor, patch] = process.versions.node.split(".").map(Number); \
    require("node:assert/strict")(major === 24 && (minor > 22 || (minor === 22 && patch >= 1)), \
    "Expected Node.js >=24.22.1 and <25; found " + process.versions.node)'

ENV RAILS_ENV=production

COPY Gemfile Gemfile.lock .ruby-version $APP_HOME/

SHELL ["/bin/ash", "-eo", "pipefail", "-c"]

# The optional bundle_github secret holds GitHub credentials for fetching the
# internal laa-cda gem. It is only exposed to this RUN step.
RUN --mount=type=secret,id=bundle_github,env=BUNDLE_GITHUB__COM \
    gem install bundler -v "$(tail -1 Gemfile.lock | tr -d " ")" \
&& bundle config without test development \
&& bundle install --jobs 4 --retry 3 \
&& rm -rf /usr/local/bundle/cache/*.gem \
&& find /usr/local/bundle/gems/ -name "*.c" -delete \
&& find /usr/local/bundle/gems/ -name "*.o" -delete

COPY package.json yarn.lock $APP_HOME/
RUN yarn install --frozen-lockfile --production --silent

COPY . $APP_HOME/

# AWS_REGION added due to https://github.com/rails/rails/issues/54139
# It is possible that it can be removed after upgrading to Rails 8.0
RUN SECRET_KEY_BASE=a-real-secret-key-is-not-needed-here \
RAILS_ENV=production \
AWS_REGION=a-real-aws-region-is-not-needed-here \
bundle exec rails assets:precompile

RUN rm -rf node_modules

# Stage 2: copies dependencies from the build stage and creates final image for running the application
FROM base
LABEL organisation="Ministry of Justice"
LABEL service="Claim for Crown Court Defence"
LABEL contact="crowncourtdefence@digital.justice.gov.uk"

RUN set -ex

ENV RAILS_ENV=production
ENV APP_HOME=/usr/src/app
WORKDIR $APP_HOME
# ENV REDIS_URL=redis://127.0.0.1:6379
ENV GRAPE_SWAGGER_ROOT_URL=http://127.0.0.1:3000

RUN apk --update-cache upgrade \
 && apk --no-cache add \
                   bash \
                   curl \
                   file \
                   libreoffice \
                   linux-headers \
                   nodejs \
                   openjdk17-jre-headless \
                   postgresql-client \
                   redis \
                   runit \
                   ttf-freefont

RUN apk add --no-cache --upgrade \
    ca-certificates \
    ca-certificates-bundle

RUN node -e 'const [major, minor, patch] = process.versions.node.split(".").map(Number); \
    require("node:assert/strict")(major === 24 && (minor > 22 || (minor === 22 && patch >= 1)), \
    "Expected Node.js >=24.22.1 and <25; found " + process.versions.node)'

RUN addgroup -g 1000 -S appgroup \
&& adduser -u 1000 -S appuser -G appgroup

COPY --from=builder /usr/local/bundle/ /usr/local/bundle/
COPY --from=builder --chown=appuser:appgroup $APP_HOME $APP_HOME

ARG VERSION_NUMBER
ARG COMMIT_ID
ARG BUILD_DATE
ARG BUILD_TAG
ARG APP_BRANCH
ARG LIVE1_DB_TASK
ENV VERSION_NUMBER=${VERSION_NUMBER}
ENV COMMIT_ID=${COMMIT_ID}
ENV BUILD_DATE=${BUILD_DATE}
ENV BUILD_TAG=${BUILD_TAG}
ENV APP_BRANCH=${APP_BRANCH}
ENV LIVE1_DB_TASK=${LIVE1_DB_TASK}

# Create tmp/pids/ needed for puma
RUN mkdir -p $APP_HOME/tmp/pids \
&& chown -R appuser:appgroup $APP_HOME

USER 1000

CMD ["./docker/docker-entrypoint.sh"]
