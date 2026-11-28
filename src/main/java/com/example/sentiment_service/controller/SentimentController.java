package com.example.sentiment_service.controller;

import com.example.sentiment_service.dto.SentimentResponse;
import com.example.sentiment_service.service.SentimentService;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/sentiment")
public class SentimentController {

    private final SentimentService service;

    public SentimentController(SentimentService service) {
        this.service = service;
    }

    @GetMapping
    public SentimentResponse analyze(@RequestParam String text) {
        String sentiment = service.analyze(text);
        return new SentimentResponse(sentiment);
    }
}
