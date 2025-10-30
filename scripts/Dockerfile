FROM postgres:16
# Копируем наш скрипт
COPY block_usage_counter.sh /block_usage_counter.sh
RUN chmod +x /block_usage_counter.sh
# ENV должны быть заранее либо секре&#109;&#109; (через docker-compose)
ENTRYPOINT ["/block_usage_counter.sh"]
CMD ["enable"]
