FROM python:3.12
WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt
COPY . .
RUN chmod +x run_bronze.sh run_silver.sh

# The source commit, logged when each loop starts. Last, so a new commit keeps the pip
# layer cached.
ARG GIT_SHA=unknown
ENV GIT_SHA=$GIT_SHA
