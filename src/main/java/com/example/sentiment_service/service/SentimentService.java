package com.example.sentiment_service.service;

import org.springframework.stereotype.Service;

import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

@Service
public class SentimentService {
    private final Set<String> POSITIVE_WORDS = Set.of("hello", "good", "great", "love", "happy");
    private final Set<String> NEGATIVE_WORDS = Set.of("bad", "hate", "terrible", "awful", "sad");

    public String analyze(String text) {
        if (text == null) return "neutral";

        String lower = text.toLowerCase(Locale.ROOT);

        String[] words = lower.split("\\W");

        boolean hasPositive = false;
        boolean hasNegative = false;

        for (String w : words){
            if (POSITIVE_WORDS.contains(w)) {
                hasPositive = true;
            }
            if (NEGATIVE_WORDS.contains(w)) {
                hasNegative = true;
            }
        }

        if (hasPositive && hasNegative) {
            return "neutral";
        }

        if (hasPositive) {
            return "positive";
        }
        if (hasNegative) {
            return "negative";
        }

        return "neutral";
    }
}
