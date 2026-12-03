package com.devops.app.controller;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.util.Map;

@RestController
@RequestMapping("/api")
public class AppController {

    @Value("${app.version}")
    private String version;

    @Value("${app.environment}")
    private String environment;

    @Value("${app.aws.region}")
    private String region;

    @GetMapping("/info")
    public Map<String, String> info() {

        return Map.of(
            "application", "devops-java-app",
            "project", "End-to-End CI/CD Pipeline on AWS EKS",
            "version", version,
            "environment", environment,
            "region", region,
            "status", "RUNNING"
        );
    }

    @GetMapping("/health")
    public Map<String, String> health() {

        return Map.of(
            "status", "UP",
            "timestamp", Instant.now().toString()
        );
    }

    @GetMapping("/version")
    public Map<String, String> version() {

        return Map.of(
            "version", version
        );
    }
}
