# Java dependency security migration

The earlier live Trivy scan reported 31 high/critical Java findings. Spring Boot is upgraded from 3.5.8 to 4.1.3 (released November 20, 2026), with the aligned dependency management platform, Spring Framework 7.0.11, Tomcat 11.0.27, Jackson 3.1.8 and Micrometer 1.17.3. Java 21 is retained. The MVC starter and MVC test starter follow the Spring Boot 4 migration guide.

Sources:
- https://spring.io/blog/2026/11/20/spring-boot-4-1-3-available-now/
- https://docs.spring.io/spring-boot/4.1/appendix/dependency-versions/coordinates.html
- https://github.com/spring-projects/spring-boot/wiki/Spring-Boot-4.0-Migration-Guide

The dependency versions above are managed defaults, not a verified resolved image inventory. Maven verification checks application endpoints, Kubernetes health probes, Prometheus metrics and the dashboard. The existing Jenkins Trivy HIGH/CRITICAL exit-code 1 gate remains unchanged. A fresh image scan is mandatory before declaring the findings resolved. Do not add ignores or disable the security gate.
