FROM hub.ugm.id/proxy/nginx:alpine

COPY . /usr/share/nginx/html

EXPOSE 80